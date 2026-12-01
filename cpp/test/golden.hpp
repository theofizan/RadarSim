// Golden vector access for the tests (files written by tools/export_golden.m).
#pragma once

#include <gtest/gtest.h>

#include <algorithm>
#include <cmath>
#include <fstream>
#include <string>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/npy.hpp"
#include "radarsim/types.hpp"

namespace golden {

inline std::string path(const std::string& file) { return std::string(RADARSIM_GOLDEN_DIR) + "/" + file; }

inline bool available() { return std::ifstream(path("radar.cfg")).good(); }

#define REQUIRE_GOLDEN()                                                                              \
    do {                                                                                              \
        if (!golden::available()) GTEST_SKIP() << "no golden vectors in " RADARSIM_GOLDEN_DIR         \
                                                  " (run tools/export_golden in MATLAB)";            \
    } while (0)

inline radarsim::RadarConfig config() { return radarsim::RadarConfig::fromFile(path("radar.cfg")); }
inline radarsim::KeyValueFile kv(const std::string& file) { return radarsim::KeyValueFile::load(path(file)); }

// rows x cols table of doubles from a 2-D .npy (an empty file gives 0 rows)
struct Table {
    std::size_t rows = 0, cols = 0;
    std::vector<double> v;
    double operator()(std::size_t i, std::size_t j) const { return v[i * cols + j]; }
};

inline Table table(const std::string& file) {
    const auto a = radarsim::loadNpy(path(file));
    Table t;
    t.v = a.asDouble();
    if (a.shape.size() == 2) {
        t.rows = a.shape[0];
        t.cols = a.shape[1];
    } else if (a.shape.size() == 1) {
        t.rows = a.shape[0];
        t.cols = 1;
    }
    return t;
}

// detection rows [s R vel snr az t rbin dbin beam_az dwell_id] of segment s
inline std::vector<radarsim::Detection> detections(const Table& t, int s) {
    std::vector<radarsim::Detection> d;
    for (std::size_t i = 0; i < t.rows; ++i) {
        if (static_cast<int>(t(i, 0)) != s) continue;
        radarsim::Detection x;
        x.R = t(i, 1);
        x.vel = t(i, 2);
        x.snr = t(i, 3);
        x.az = t(i, 4);
        x.t = t(i, 5);
        x.rbin = static_cast<int>(t(i, 6));
        x.dbin = static_cast<int>(t(i, 7));
        x.beam_az = t(i, 8);
        x.dwell_id = static_cast<int>(t(i, 9));
        d.push_back(x);
    }
    return d;
}

// relative closeness with an absolute floor
inline ::testing::AssertionResult near(double a, double b, double rel, double abs_floor = 0) {
    const double tol = rel * std::max(std::abs(a), std::abs(b)) + abs_floor;
    if (std::abs(a - b) <= tol || (std::isnan(a) && std::isnan(b)) || a == b) return ::testing::AssertionSuccess();
    return ::testing::AssertionFailure() << a << " vs " << b << " (diff " << a - b << ", tol " << tol << ")";
}

// tolerance of the signal processing chain for the build's precision
constexpr double kRel = sizeof(radarsim::real) == 4 ? 1e-3 : 1e-7;

}  // namespace golden
