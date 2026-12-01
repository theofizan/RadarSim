#include "radarsim/cfar.hpp"

#include <algorithm>
#include <cmath>
#include <complex>
#include <functional>
#include <stdexcept>

#include "radarsim/waveform.hpp"

namespace radarsim {

CfarWindow cfarWindow(const CfarConfig& cfar, int step) {
    const int gr = cfar.guard[0], gd = cfar.guard[1];
    const int tr = cfar.ref[0], td = cfar.ref[1];
    CfarWindow win;
    win.L = gr + tr * step;
    win.w = gd + td;
    const int L = win.L, w = win.w;
    win.mask.resize(2 * L + 1, 2 * w + 1, 0);
    std::vector<int> ref_rows{0};
    for (int i = 1; i <= tr; ++i) {
        ref_rows.push_back(gr + step * i);
        ref_rows.push_back(-(gr + step * i));
    }
    for (int r : ref_rows) {
        for (int c = 0; c <= 2 * w; ++c) win.mask(L + r, c) = 1;
    }
    for (int r = -gr; r <= gr; ++r) {           // guard cells and CUT
        for (int c = td; c <= 2 * w - td; ++c) win.mask(L + r, c) = 0;
    }
    for (int r = 0; r <= 2 * L; ++r) {
        for (int c = 0; c <= 2 * w; ++c) {
            if (!win.mask(r, c)) continue;
            const CfarWindow::Offset o{r - L, c - w};
            win.all.push_back(o);
            if (o.dr < 0) win.before.push_back(o);
            if (o.dr > 0) win.after.push_back(o);
        }
    }
    return win;
}

double cfarAlpha(const CfarConfig& cfar, int step, int M, const std::string& mti) {
    const CfarWindow win = cfarWindow(cfar, step);
    const int N = win.count();
    if (cfar.type == "CA") return N * (std::pow(cfar.pfa, -1.0 / N) - 1);

    // effective independent cells per half: Doppler bins are correlated by the window,
    // rho_k = |DFT(w^2)|_k / sum(w^2), a row of nc = 2w+1 bins counts as nc^2 / sum |rho_(i-j)|^2
    const int Me = M - (mti == "2pulse" ? 1 : 0) - (mti == "3pulse" ? 2 : 0);
    const auto h = hammingWindow(Me);
    double sw = 0;
    for (double v : h) sw += v * v;
    const int nc = 2 * win.w + 1;
    std::vector<double> rho(nc);
    for (int k = 0; k < nc; ++k) {
        std::complex<double> s = 0;
        for (int n = 0; n < Me; ++n) s += h[n] * h[n] * std::exp(std::complex<double>(0, -2 * kPi * n * k / M));
        rho[k] = std::abs(s) / sw;
    }
    double den = 0;
    for (int i = 0; i < nc; ++i) {
        for (int j = 0; j < nc; ++j) den += rho[std::abs(i - j)] * rho[std::abs(i - j)];
    }
    const double n_half = static_cast<double>(win.before.size());
    const int n = std::max(static_cast<int>(std::lround(n_half * nc / den)), 1);
    std::vector<double> lc(n);
    for (int k = 0; k < n; ++k) lc[k] = std::lgamma(n + k) - std::lgamma(k + 1.0) - std::lgamma(static_cast<double>(n));
    auto so = [&](double b) {
        double s = 0;
        for (int k = 0; k < n; ++k) s += std::exp(lc[k] - (n + k) * std::log(2 + b));
        return 2 * s;
    };
    std::function<double(double)> pf;
    if (cfar.type == "SOCA") {
        pf = [&](double a) { return so(a / n); };
    } else if (cfar.type == "GOCA") {
        pf = [&](double a) { return 2 * std::pow(1 + a / n, -n) - so(a / n); };
    } else if (cfar.type == "OS") {
        const int k = static_cast<int>(std::lround(cfar.os_rank * N));
        pf = [N, k](double a) {
            double s = 0;
            for (int i = 0; i < k; ++i) s += std::log(N - i) - std::log(N - i + a);
            return std::exp(s);
        };
    } else {
        throw std::invalid_argument("unknown CFAR type " + cfar.type);
    }
    double lo = std::log(1e-3), hi = std::log(1e6);   // Pfa falls with alpha
    for (int it = 0; it < 80; ++it) {
        const double mid = (lo + hi) / 2;
        if (pf(std::exp(mid)) > cfar.pfa) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    return std::exp(hi);
}

CfarResult cfar2d(const Array2<real>& P, const CfarConfig& cfar, const CfarWindow& win, double alpha,
                  int blind, const std::vector<uint8_t>& notch) {
    const int Nr = static_cast<int>(P.rows);
    const int M = static_cast<int>(P.cols);
    const int L = win.L;
    const int r0 = blind + L, r1 = Nr - L - 1;   // tested rows (0-based, inclusive)
    CfarResult out;
    out.noise.resize(Nr, M, std::numeric_limits<real>::infinity());
    auto at = [&](int r, int d) { return static_cast<double>(P(r, ((d % M) + M) % M)); };
    auto mean = [&](const std::vector<CfarWindow::Offset>& offs, int r, int d) {
        double s = 0;
        for (const auto& o : offs) s += at(r + o.dr, d + o.dd);
        return s / static_cast<double>(offs.size());
    };
    const bool os = cfar.type == "OS";
    const int k_os = static_cast<int>(std::lround(cfar.os_rank * win.count()));
    std::vector<double> vals(win.all.size());
    for (int r = std::max(r0, 0); r <= r1; ++r) {
        for (int d = 0; d < M; ++d) {
            if (!notch.empty() && notch[d]) continue;
            double nz;
            if (cfar.type == "CA") {
                nz = mean(win.all, r, d);
            } else if (cfar.type == "GOCA") {
                nz = std::max(mean(win.before, r, d), mean(win.after, r, d));
            } else if (cfar.type == "SOCA") {
                nz = std::min(mean(win.before, r, d), mean(win.after, r, d));
            } else if (os) {
                for (std::size_t i = 0; i < win.all.size(); ++i) vals[i] = at(r + win.all[i].dr, d + win.all[i].dd);
                std::nth_element(vals.begin(), vals.begin() + (k_os - 1), vals.end());
                nz = vals[k_os - 1];
            } else {
                throw std::invalid_argument("unknown CFAR type " + cfar.type);
            }
            out.noise(r, d) = static_cast<real>(nz);
        }
    }
    // threshold crossings that are 3 x 3 local peaks (circular in Doppler), find() order
    for (int d = 0; d < M; ++d) {
        for (int r = std::max(r0, 0); r <= r1; ++r) {
            const double p = P(r, d);
            if (!(p > alpha * static_cast<double>(out.noise(r, d)))) continue;
            bool peak = true;
            for (int a = std::max(r - 1, 0); a <= std::min(r + 1, Nr - 1) && peak; ++a) {
                for (int b = d - 1; b <= d + 1; ++b) {
                    if (at(a, b) > p) {
                        peak = false;
                        break;
                    }
                }
            }
            if (peak) {
                out.ri.push_back(r);
                out.di.push_back(d);
            }
        }
    }
    return out;
}

}  // namespace radarsim
