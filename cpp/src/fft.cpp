#include "radarsim/fft.hpp"

#include <cmath>
#include <stdexcept>
#include <utility>

namespace radarsim {

bool isPowerOfTwo(std::size_t n) { return n > 0 && (n & (n - 1)) == 0; }

std::size_t nextPowerOfTwo(std::size_t n) {
    std::size_t p = 1;
    while (p < n) p <<= 1;
    return p;
}

Fft::Fft(std::size_t n) : n_(n), pow2_(isPowerOfTwo(n)) {
    if (n == 0) throw std::invalid_argument("FFT length must be positive");
    if (pow2_) {
        rev_.resize(n);
        std::size_t bits = 0;
        while ((std::size_t{1} << bits) < n) ++bits;
        for (std::size_t i = 0; i < n; ++i) {
            std::size_t r = 0;
            for (std::size_t b = 0; b < bits; ++b) r |= ((i >> b) & 1u) << (bits - 1 - b);
            rev_[i] = r;
        }
        tw_.resize(n / 2);
        for (std::size_t k = 0; k < n / 2; ++k) {
            const double a = -2.0 * kPi * static_cast<double>(k) / static_cast<double>(n);
            tw_[k] = cplx(static_cast<real>(std::cos(a)), static_cast<real>(std::sin(a)));
        }
    } else {
        const std::size_t m = nextPowerOfTwo(2 * n - 1);
        sub_ = std::make_unique<Fft>(m);
        chirp_.resize(n);
        for (std::size_t k = 0; k < n; ++k) {
            // k^2 mod 2n keeps the angle small and exact for large n
            const double kk = static_cast<double>((k * k) % (2 * n));
            const double a = -kPi * kk / static_cast<double>(n);
            chirp_[k] = cplx(static_cast<real>(std::cos(a)), static_cast<real>(std::sin(a)));
        }
        chirp_fft_.assign(m, cplx(0));
        chirp_fft_[0] = std::conj(chirp_[0]);
        for (std::size_t k = 1; k < n; ++k) {
            chirp_fft_[k] = std::conj(chirp_[k]);
            chirp_fft_[m - k] = std::conj(chirp_[k]);
        }
        sub_->forward(chirp_fft_.data());
        work_.resize(m);
    }
}

Fft::~Fft() = default;
Fft::Fft(Fft&&) noexcept = default;
Fft& Fft::operator=(Fft&&) noexcept = default;

void Fft::forward(cplx* data) const {
    if (pow2_) {
        radix2(data, false);
    } else {
        bluestein(data, false);
    }
}

void Fft::inverse(cplx* data) const {
    if (pow2_) {
        radix2(data, true);
    } else {
        bluestein(data, true);
    }
    const real s = real(1) / static_cast<real>(n_);
    for (std::size_t i = 0; i < n_; ++i) data[i] *= s;
}

void Fft::radix2(cplx* x, bool inv) const {
    const std::size_t n = n_;
    for (std::size_t i = 0; i < n; ++i) {
        if (i < rev_[i]) std::swap(x[i], x[rev_[i]]);
    }
    for (std::size_t len = 2; len <= n; len <<= 1) {
        const std::size_t half = len / 2;
        const std::size_t step = n / len;
        for (std::size_t i = 0; i < n; i += len) {
            for (std::size_t j = 0; j < half; ++j) {
                cplx w = tw_[j * step];
                if (inv) w = std::conj(w);
                const cplx u = x[i + j];
                const cplx v = x[i + j + half] * w;
                x[i + j] = u + v;
                x[i + j + half] = u - v;
            }
        }
    }
}

void Fft::bluestein(cplx* x, bool inv) const {
    // X[k] = w[k] sum_n (x[n] w[n]) conj(w[k-n]); inverse via conj(FFT(conj(x)))
    const std::size_t n = n_;
    const std::size_t m = sub_->size();
    for (std::size_t k = 0; k < n; ++k) {
        const cplx v = inv ? std::conj(x[k]) : x[k];
        work_[k] = v * chirp_[k];
    }
    for (std::size_t k = n; k < m; ++k) work_[k] = cplx(0);
    sub_->forward(work_.data());
    for (std::size_t k = 0; k < m; ++k) work_[k] *= chirp_fft_[k];
    sub_->inverse(work_.data());
    for (std::size_t k = 0; k < n; ++k) {
        const cplx v = work_[k] * chirp_[k];
        x[k] = inv ? std::conj(v) : v;
    }
}

}  // namespace radarsim
