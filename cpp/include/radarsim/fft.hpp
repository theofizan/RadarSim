// RadarSim C++ port: complex FFT of a fixed length.
//
// Same definitions as MATLAB: forward X[k] = sum x[n] exp(-2 pi i n k / N), inverse scaled
// by 1/N. Radix-2 for powers of two (Nfft and the Doppler FFT of the campus radar), Bluestein
// for any other length. No dependencies; swap in FFTW / KissFFT / a vendor FFT behind this
// interface for speed on the target (docs/cpp_port.md, section 6).
#pragma once

#include <cstddef>
#include <memory>
#include <vector>

#include "radarsim/types.hpp"

namespace radarsim {

class Fft {
public:
    explicit Fft(std::size_t n);
    ~Fft();
    Fft(Fft&&) noexcept;
    Fft& operator=(Fft&&) noexcept;
    Fft(const Fft&) = delete;
    Fft& operator=(const Fft&) = delete;

    std::size_t size() const { return n_; }
    void forward(cplx* data) const;   // in place, n_ elements
    void inverse(cplx* data) const;   // in place, scaled by 1/n_

private:
    void radix2(cplx* data, bool inverse) const;
    void bluestein(cplx* data, bool inverse) const;

    std::size_t n_ = 0;
    bool pow2_ = true;
    std::vector<std::size_t> rev_;    // bit reversal permutation (radix 2)
    std::vector<cplx> tw_;            // twiddles exp(-2 pi i k / n), k < n/2 (radix 2)
    // Bluestein: chirp w[k] = exp(-i pi k^2 / n), its padded FFT, and a radix-2 FFT of size m
    std::vector<cplx> chirp_;
    std::vector<cplx> chirp_fft_;
    std::unique_ptr<Fft> sub_;
    mutable std::vector<cplx> work_;
};

bool isPowerOfTwo(std::size_t n);
std::size_t nextPowerOfTwo(std::size_t n);   // smallest 2^k >= n (MATLAB 2^nextpow2(n))

}  // namespace radarsim
