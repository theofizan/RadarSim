#include "radarsim/signal_processor.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace radarsim {

namespace {

double undb(double x) { return std::pow(10.0, x / 10.0); }

double matlabMod(double a, double m) { return a - std::floor(a / m) * m; }

}  // namespace

ProcessorParams makeParams(const Waveform& wf, const ProcConfig& proc, const HardwareConfig& hw) {
    ProcessorParams p;
    p.mode = wf.name;
    p.M = wf.M;
    p.N = wf.num_samples;
    p.Nfft = wf.Nfft;
    p.H = wf.H;
    p.mti = proc.mti;
    p.cfar = proc.cfar;
    p.win = cfarWindow(proc.cfar, wf.cfar_step);
    p.alpha = cfarAlpha(proc.cfar, wf.cfar_step, wf.M, proc.mti);
    p.num_tx = wf.num_tx;
    p.blind = hw.blanking ? wf.num_tx : 0;
    p.notch.assign(wf.M, 0);
    if (proc.notch_v > 0) {
        for (int k = 0; k < wf.M; ++k) p.notch[k] = std::abs(wf.vel[k]) <= proc.notch_v;
    }
    p.psl = wf.psl;
    p.psl_dop = undb(proc.doppler_sidelobe_dB);
    p.margin = undb(proc.blank_margin_dB);
    return p;
}

void toComplex(const Array2<Iq16>& in, Array2<cplx>& out) {
    out.resize(in.rows, in.cols);
    for (std::size_t i = 0; i < in.size(); ++i) out.data[i] = cplx(in.data[i].i, in.data[i].q);
}

void pulseCompress(Array2<cplx>& x, const std::vector<cplx>& H, const Fft& fft) {
    const std::size_t Nfft = fft.size();
    const std::size_t N = x.cols;
    std::vector<cplx> buf(Nfft);
    for (std::size_t m = 0; m < x.rows; ++m) {
        cplx* row = x.row(m);
        std::copy(row, row + std::min(N, Nfft), buf.begin());
        std::fill(buf.begin() + static_cast<std::ptrdiff_t>(std::min(N, Nfft)), buf.end(), cplx(0));
        fft.forward(buf.data());
        for (std::size_t k = 0; k < Nfft; ++k) buf[k] *= H[k];
        fft.inverse(buf.data());
        std::copy(buf.begin(), buf.begin() + static_cast<std::ptrdiff_t>(N), row);
    }
}

Array2<cplx> mtiFilter(const Array2<cplx>& y, const std::string& mti) {
    const std::size_t M = y.rows, N = y.cols;
    if (mti == "none") return y;
    if (mti == "2pulse") {
        Array2<cplx> o(M - 1, N);
        for (std::size_t m = 0; m + 1 < M; ++m) {
            for (std::size_t n = 0; n < N; ++n) o(m, n) = y(m + 1, n) - y(m, n);
        }
        return o;
    }
    if (mti == "3pulse") {
        Array2<cplx> o(M - 2, N);
        for (std::size_t m = 0; m + 2 < M; ++m) {
            for (std::size_t n = 0; n < N; ++n) o(m, n) = y(m + 2, n) - real(2) * y(m + 1, n) + y(m, n);
        }
        return o;
    }
    if (mti == "mean") {
        // zero-Doppler canceler: subtract each range bin's slow-time mean
        std::vector<std::complex<double>> s(N, 0.0);
        for (std::size_t m = 0; m < M; ++m) {
            for (std::size_t n = 0; n < N; ++n) s[n] += std::complex<double>(y(m, n));
        }
        Array2<cplx> o = y;
        for (std::size_t n = 0; n < N; ++n) {
            const cplx mu(s[n] / static_cast<double>(M));
            for (std::size_t m = 0; m < M; ++m) o(m, n) -= mu;
        }
        return o;
    }
    throw std::invalid_argument("unknown MTI type " + mti);
}

void dopplerProcess(const Array2<cplx>& y, int M, const Fft& fft, Array2<cplx>& X) {
    const int Me = static_cast<int>(y.rows);
    const int N = static_cast<int>(y.cols);
    const auto w = hammingWindow(Me);
    const int shift = M - M / 2;   // fftshift: output bin k holds FFT bin (k + ceil(M/2)) mod M
    X.resize(N, M);
    std::vector<cplx> buf(M);
    for (int n = 0; n < N; ++n) {
        for (int m = 0; m < Me && m < M; ++m) buf[m] = y(m, n) * static_cast<real>(w[m]);
        for (int m = Me; m < M; ++m) buf[m] = cplx(0);
        fft.forward(buf.data());
        cplx* out = X.row(n);
        for (int k = 0; k < M; ++k) out[k] = buf[(k + shift) % M];
    }
}

std::vector<int> blankSidelobes(const std::vector<int>& ri, const std::vector<int>& di, const Array2<real>& P,
                                double psl_range, double psl_doppler, int range_extent, double margin) {
    const double M = static_cast<double>(P.cols);
    const std::size_t n = ri.size();
    std::vector<double> pk(n);
    for (std::size_t k = 0; k < n; ++k) pk[k] = P(ri[k], di[k]);
    std::vector<int> keep;
    for (std::size_t j = 0; j < n; ++j) {
        bool drop = false;
        for (std::size_t i = 0; i < n && !drop; ++i) {
            if (pk[i] <= pk[j]) continue;
            const double dd = std::abs(matlabMod(di[j] - di[i] + M / 2, M) - M / 2);
            const int dr = std::abs(ri[j] - ri[i]);
            const bool range_sl = dd <= 1 && dr <= range_extent && pk[j] < margin * psl_range * pk[i];
            const bool dop_sl = dr <= 1 && pk[j] < margin * psl_doppler * pk[i];
            drop = range_sl || dop_sl;
        }
        if (!drop) keep.push_back(static_cast<int>(j));
    }
    return keep;
}

double median(std::vector<real> v) {
    if (v.empty()) return 0;
    const std::size_t h = v.size() / 2;
    std::nth_element(v.begin(), v.begin() + static_cast<std::ptrdiff_t>(h), v.end());
    const double hi = v[h];
    if (v.size() % 2) return hi;
    const double lo = *std::max_element(v.begin(), v.begin() + static_cast<std::ptrdiff_t>(h));
    return (lo + hi) / 2;
}

SignalProcessor::SignalProcessor(const RadarConfig& cfg, const std::map<std::string, Waveform>& modes)
    : hw_(cfg.hw) {
    for (const auto& kv : modes) {
        const Waveform& wf = kv.second;
        modes_.emplace(kv.first, ModeData{wf, makeParams(wf, cfg.proc, cfg.hw), Fft(wf.Nfft), Fft(wf.M), 0.0});
    }
}

const ProcessorParams& SignalProcessor::params(const std::string& mode) const { return modes_.at(mode).prm; }
const Waveform& SignalProcessor::waveform(const std::string& mode) const { return modes_.at(mode).wf; }

void SignalProcessor::setCalibration(const std::string& mode, double median_power) {
    modes_.at(mode).cal = median_power;
}

void SignalProcessor::rangeDoppler(const Array2<Iq16>& x, const ModeData& md, Array2<cplx>& X) const {
    Array2<cplx> y;
    toComplex(x, y);
    pulseCompress(y, md.prm.H, md.fft_range);
    dopplerProcess(mtiFilter(y, md.prm.mti), md.prm.M, md.fft_doppler, X);
}

void SignalProcessor::calibrate(const IqCube& noise_only) {
    ModeData& md = modes_.at(noise_only.dwell.mode);
    Array2<cplx> X;
    rangeDoppler(noise_only.sum, md, X);
    std::vector<real> p(X.size());
    for (std::size_t i = 0; i < X.size(); ++i) p[i] = std::norm(X.data[i]);
    md.cal = median(std::move(p));
}

DwellResult SignalProcessor::process(const IqCube& cube) const {
    const ModeData& md = modes_.at(cube.dwell.mode);
    const ProcessorParams& prm = md.prm;
    const Waveform& wf = md.wf;
    DwellResult res;
    res.dwell = cube.dwell;

    Array2<cplx> Xs, Xd;
    rangeDoppler(cube.sum, md, Xs);
    rangeDoppler(cube.del, md, Xd);
    res.P.resize(Xs.rows, Xs.cols);
    double psum = 0;
    std::complex<double> cross = 0;
    for (std::size_t i = 0; i < Xs.size(); ++i) {
        res.P.data[i] = std::norm(Xs.data[i]);
        psum += res.P.data[i];
        cross += std::complex<double>(Xd.data[i]) * std::conj(std::complex<double>(Xs.data[i]));
    }
    res.median = median(res.P.data);
    res.strobe_ratio = cross.real() / psum;
    if (md.cal > 0) res.noise_rise_dB = 10 * std::log10(res.median / md.cal);
    double bw, km;
    hw_.calAt(cube.dwell.az, bw, km);
    res.strobe_az = cube.dwell.az + res.strobe_ratio * bw / km;

    const CfarResult c = cfar2d(res.P, prm.cfar, prm.win, prm.alpha, prm.blind, prm.notch);
    res.num_cfar = static_cast<int>(c.ri.size());
    const auto keep = blankSidelobes(c.ri, c.di, res.P, prm.psl, prm.psl_dop, prm.num_tx, prm.margin);
    for (int k : keep) {
        const int r = c.ri[k], d = c.di[k];
        const double y1 = res.P(r - 1, d), y2 = res.P(r, d), y3 = res.P(r + 1, d);
        const double den = y1 - 2 * y2 + y3;
        double delta = 0;
        if (den != 0) delta = std::max(std::min(0.5 * (y1 - y3) / den, 0.5), -0.5);
        const double ratio = (std::complex<double>(Xd(r, d)) / std::complex<double>(Xs(r, d))).real();
        Detection det;
        det.R = (r + delta) * wf.dR;
        det.vel = wf.vel[d];
        det.snr = res.P(r, d) / static_cast<double>(c.noise(r, d));
        det.az = cube.dwell.az + ratio * bw / km;
        det.t = cube.dwell.t0 + wf.duration / 2;
        det.rbin = r;
        det.dbin = d;
        det.beam_az = cube.dwell.az;
        det.dwell_id = cube.dwell.id;
        res.dets.push_back(det);
    }
    return res;
}

std::vector<Detection> mergeBeams(const std::vector<Detection>& dets, const MergeConfig& merge, double dR,
                                  double beamwidth) {
    std::vector<bool> keep(dets.size(), true);
    for (std::size_t i = 0; i < dets.size(); ++i) {
        for (std::size_t j = i + 1; j < dets.size(); ++j) {
            const bool same = std::abs(dets[i].R - dets[j].R) < merge.range_bins * dR &&
                              std::abs(dets[i].vel - dets[j].vel) < merge.vel &&
                              std::abs(dets[i].az - dets[j].az) < merge.beamwidths * beamwidth;
            if (same) {
                if (dets[i].snr >= dets[j].snr) {
                    keep[j] = false;
                } else {
                    keep[i] = false;
                }
            }
        }
    }
    std::vector<Detection> out;
    for (std::size_t i = 0; i < dets.size(); ++i) {
        if (keep[i]) out.push_back(dets[i]);
    }
    return out;
}

}  // namespace radarsim
