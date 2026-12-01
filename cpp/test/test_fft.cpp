// FFT against a direct DFT, radix 2 and Bluestein lengths.
#include <gtest/gtest.h>

#include <cmath>
#include <random>

#include "radarsim/fft.hpp"

using namespace radarsim;

namespace {

std::vector<std::complex<double>> dft(const std::vector<cplx>& x) {
    const std::size_t n = x.size();
    std::vector<std::complex<double>> X(n, 0.0);
    for (std::size_t k = 0; k < n; ++k) {
        for (std::size_t i = 0; i < n; ++i) {
            const double a = -2 * kPi * static_cast<double>((i * k) % n) / static_cast<double>(n);
            X[k] += std::complex<double>(x[i]) * std::complex<double>(std::cos(a), std::sin(a));
        }
    }
    return X;
}

}  // namespace

class FftLength : public ::testing::TestWithParam<std::size_t> {};

TEST_P(FftLength, MatchesDftAndInverts) {
    const std::size_t n = GetParam();
    std::mt19937 rng(static_cast<unsigned>(n));
    std::normal_distribution<double> g;
    std::vector<cplx> x(n);
    for (auto& v : x) v = cplx(static_cast<real>(g(rng)), static_cast<real>(g(rng)));
    const auto ref = dft(x);
    std::vector<cplx> y = x;
    const Fft f(n);
    f.forward(y.data());
    const double tol = (sizeof(real) == 4 ? 1e-4 : 1e-10) * std::sqrt(static_cast<double>(n)) * 4;
    for (std::size_t k = 0; k < n; ++k) EXPECT_NEAR(std::abs(std::complex<double>(y[k]) - ref[k]), 0, tol) << "bin " << k;
    f.inverse(y.data());
    for (std::size_t k = 0; k < n; ++k) EXPECT_NEAR(std::abs(y[k] - x[k]), 0, tol) << "sample " << k;
}

INSTANTIATE_TEST_SUITE_P(Lengths, FftLength, ::testing::Values(1, 2, 8, 12, 100, 213, 512, 1024));

TEST(Fft, NextPowerOfTwoMatchesMatlab) {
    EXPECT_EQ(nextPowerOfTwo(1), 1u);
    EXPECT_EQ(nextPowerOfTwo(313), 512u);
    EXPECT_EQ(nextPowerOfTwo(512), 512u);
    EXPECT_TRUE(isPowerOfTwo(1024));
    EXPECT_FALSE(isPowerOfTwo(213));
}
