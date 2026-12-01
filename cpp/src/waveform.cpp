#include "radarsim/waveform.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

#include "radarsim/fft.hpp"

namespace radarsim {

namespace {

using cd = std::complex<double>;

double codePhase(double t, const ModeConfig& m, const std::string& code, int N) {
    if (code == "P4") {
        if (N <= 0) N = std::max(static_cast<int>(std::lround(m.B * m.tau)), 1);
        const double n = std::min(std::floor(t / (m.tau / N) + 1e-9), static_cast<double>(N - 1));
        return kPi * n * n / N - kPi * n;
    }
    if (code == "Barker13") {
        static const int b[13] = {1, 1, 1, 1, 1, -1, -1, 1, 1, -1, 1, -1, 1};
        const int n = static_cast<int>(std::min(std::floor(t / (m.tau / 13) + 1e-9) + 1, 13.0));
        return b[n - 1] < 0 ? kPi : 0.0;
    }
    throw std::invalid_argument("unknown phase code " + code);
}

// full convolution of a with conj(fliplr(b)): the matched filter output
std::vector<cd> xcorr(const std::vector<cd>& a, const std::vector<cd>& b) {
    const std::size_t na = a.size(), nb = b.size();
    std::vector<cd> out(na + nb - 1, cd(0));
    for (std::size_t i = 0; i < na; ++i) {
        for (std::size_t j = 0; j < nb; ++j) out[i + j] += a[i] * std::conj(b[nb - 1 - j]);
    }
    return out;
}

}  // namespace

std::vector<double> hammingWindow(int n) {
    std::vector<double> w(static_cast<std::size_t>(std::max(n, 0)), 1.0);
    if (n <= 1) return w;
    for (int i = 0; i < n; ++i) w[i] = 0.54 - 0.46 * std::cos(2 * kPi * i / (n - 1));
    return w;
}

std::vector<cd> generatePulse(const ModeConfig& m, const std::vector<double>& t) {
    std::vector<cd> s(t.size(), cd(0));
    for (std::size_t i = 0; i < t.size(); ++i) {
        const double tt = t[i];
        if (!(tt >= 0 && tt < m.tau)) continue;
        if (m.type == "LFM") {
            const double k = m.B / m.tau;
            const double u = tt - m.tau / 2;
            s[i] = std::exp(cd(0, kPi * k * u * u));
        } else if (m.type == "phase") {
            s[i] = std::exp(cd(0, codePhase(tt, m, m.phase_code, 0)));
        } else {
            throw std::invalid_argument("pulse type not ported: " + m.type);
        }
    }
    return s;
}

double peakSidelobe(const std::vector<cd>& tx, const std::vector<cd>& ref) {
    const auto c = xcorr(tx, ref);
    std::vector<double> r(c.size());
    double mx = 0;
    std::size_t im = 0;
    for (std::size_t i = 0; i < c.size(); ++i) {
        r[i] = std::norm(c[i]);
        if (r[i] > mx) {
            mx = r[i];
            im = i;
        }
    }
    for (auto& v : r) v /= mx;
    std::size_t lo = im, hi = im;
    while (lo > 0 && r[lo - 1] < r[lo]) --lo;
    while (hi + 1 < r.size() && r[hi + 1] < r[hi]) ++hi;
    for (std::size_t i = lo; i <= hi; ++i) r[i] = 0;   // mainlobe down to its first nulls
    return *std::max_element(r.begin(), r.end());
}

Waveform design(const ModeConfig& m, const HardwareConfig& hw) {
    Waveform wf;
    wf.name = m.name;
    wf.type = m.type;
    wf.tau = m.tau;
    wf.B = m.B;
    wf.PRF = m.PRF.at(0);
    wf.PRI = 1 / wf.PRF;
    wf.M = m.pulses;
    wf.duration = wf.M * wf.PRI;
    wf.fs = hw.fs;
    wf.dR = hw.dR;
    wf.lambda = hw.lambda;
    wf.R_amb = std::round(wf.PRI * hw.fs) * hw.dR;
    double win = wf.PRI;
    if (m.rx_window > 0) win = std::min(m.rx_window, wf.PRI);
    wf.num_samples = static_cast<int>(std::lround(win * hw.fs));
    wf.num_tx = static_cast<int>(std::lround(m.tau * hw.fs));
    wf.R_max = wf.num_samples * hw.dR;
    wf.R_blind = wf.num_tx * hw.dR;
    wf.v_unamb = wf.PRF * hw.lambda / 4;
    wf.v_res = hw.lambda / (2 * wf.duration);
    wf.vel.resize(wf.M);
    for (int k = 0; k < wf.M; ++k) {
        const double fd = (k - wf.M / 2) * wf.PRF / wf.M;   // fftshift order: zero Doppler at bin M/2 (floor)
        wf.vel[k] = fd * hw.lambda / 2;
    }

    std::vector<double> t(wf.num_tx);
    for (int i = 0; i < wf.num_tx; ++i) t[i] = i / hw.fs;
    wf.tx = generatePulse(m, t);
    wf.taper = m.taper;
    if (m.taper == "auto") wf.taper = (m.type == "LFM") ? "hamming" : "none";
    wf.ref = wf.tx;
    if (wf.taper == "hamming") {
        const auto w = hammingWindow(wf.num_tx);
        for (int i = 0; i < wf.num_tx; ++i) wf.ref[i] *= w[i];
    }
    wf.Nfft = static_cast<int>(nextPowerOfTwo(static_cast<std::size_t>(wf.num_samples + wf.num_tx)));
    std::vector<cplx> h(wf.Nfft, cplx(0));
    for (int i = 0; i < wf.num_tx; ++i) h[i] = cplx(static_cast<real>(wf.ref[i].real()), static_cast<real>(wf.ref[i].imag()));
    Fft(wf.Nfft).forward(h.data());
    wf.H.resize(wf.Nfft);
    for (int i = 0; i < wf.Nfft; ++i) wf.H[i] = std::conj(h[i]);

    double e = 0;
    cd dot = 0;
    for (int i = 0; i < wf.num_tx; ++i) {
        e += std::norm(wf.ref[i]);
        dot += wf.tx[i] * std::conj(wf.ref[i]);
    }
    wf.pc_gain = std::norm(dot) / e;

    // worst peak sidelobe over fractional sample delays 0, 0.1, ..., 0.9
    wf.psl = 0;
    std::vector<double> td(wf.num_tx + 1);
    for (int k = 0; k <= 9; ++k) {
        const double d = k / 10.0;
        for (int i = 0; i <= wf.num_tx; ++i) td[i] = i / hw.fs - d / hw.fs;
        wf.psl = std::max(wf.psl, peakSidelobe(generatePulse(m, td), wf.ref));
    }

    // CFAR reference spacing: first lag where the filter's autocorrelation falls below 0.2
    const auto rr = xcorr(wf.ref, wf.ref);
    const double r0 = std::abs(rr[wf.num_tx - 1]);
    wf.cfar_step = 1;
    for (std::size_t l = 0; wf.num_tx - 1 + l < rr.size(); ++l) {
        if (std::abs(rr[wf.num_tx - 1 + l]) / r0 < 0.2) {
            wf.cfar_step = static_cast<int>(l);
            break;
        }
    }
    if (wf.cfar_step == 0) wf.cfar_step = 1;
    return wf;
}

}  // namespace radarsim
