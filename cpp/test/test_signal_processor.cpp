// IQ -> range-Doppler map -> CFAR -> detections, against MATLAB on the recorded campus dwells.
#include <gtest/gtest.h>

#include <fstream>

#include "golden.hpp"
#include "radarsim/controller.hpp"
#include "radarsim/signal_processor.hpp"

using namespace radarsim;

namespace {

int numDwells() {
    int n = 0;
    while (std::ifstream(golden::path("dwell" + std::to_string(n + 1) + ".cfg")).good()) ++n;
    return n;
}

IqCube loadCube(int k, const KeyValueFile& meta) {
    IqCube c;
    c.sum = loadIq16(golden::path("dwell" + std::to_string(k) + "_sum.npy"));
    c.del = loadIq16(golden::path("dwell" + std::to_string(k) + "_del.npy"));
    c.dwell.id = static_cast<int>(meta.num("id"));
    c.dwell.type = meta.str("type");
    c.dwell.az = meta.num("az");
    c.dwell.t0 = meta.num("t0");
    c.dwell.mode = meta.str("mode");
    c.dwell.duration = meta.num("duration");
    return c;
}

}  // namespace

class GoldenDwell : public ::testing::TestWithParam<int> {
protected:
    void SetUp() override {
        REQUIRE_GOLDEN();
        if (GetParam() > numDwells()) GTEST_SKIP() << "no dwell " << GetParam();
        cfg = golden::config();
        ctrl = std::make_unique<RadarController>(cfg);
        const auto cal = golden::kv("calibration.cfg");
        for (const auto& kv : cfg.modes) ctrl->processor().setCalibration(kv.first, cal.num(kv.first));
        meta = golden::kv("dwell" + std::to_string(GetParam()) + ".cfg");
        cube = loadCube(GetParam(), meta);
    }
    RadarConfig cfg;
    std::unique_ptr<RadarController> ctrl;
    KeyValueFile meta;
    IqCube cube;
};

TEST_P(GoldenDwell, RangeDopplerMapMatchesMatlab) {
    const DwellResult r = ctrl->processor().process(cube);
    const auto g = loadNpy(golden::path("dwell" + std::to_string(GetParam()) + "_P.npy"));
    ASSERT_EQ(g.shape.size(), 2u);
    ASSERT_EQ(r.P.rows, g.shape[0]);
    ASSERT_EQ(r.P.cols, g.shape[1]);
    const auto P = g.asDouble();
    const double pmax = meta.num("P_max");
    double worst = 0;
    std::size_t bad = 0;
    for (std::size_t i = 0; i < P.size(); ++i) {
        // golden map is float32: 6e-8 relative, plus FFT rounding relative to the map peak
        const double tol = std::max(1e-6, golden::kRel) * std::abs(P[i]) + golden::kRel * 1e-5 * pmax;
        const double e = std::abs(r.P.data[i] - P[i]);
        worst = std::max(worst, e / pmax);
        bad += e > tol;
    }
    EXPECT_EQ(bad, 0u) << "worst error " << worst << " of the map peak";
    // float: the noise cells carry the rounding left after the canceler removes the leakage (~1e-4)
    const double rel_med = sizeof(real) == 4 ? 1e-3 : 1e-6;
    EXPECT_TRUE(golden::near(r.median, meta.num("median"), rel_med));
    EXPECT_TRUE(golden::near(r.strobe_ratio, meta.num("strobe_ratio"), golden::kRel * 10, 1e-9));
    EXPECT_TRUE(golden::near(r.strobe_az, meta.num("strobe_az"), golden::kRel, 1e-9));
    EXPECT_TRUE(golden::near(r.noise_rise_dB, meta.num("noise_rise_dB"), rel_med, rel_med));
}

TEST_P(GoldenDwell, CfarPeaksMatchMatlab) {
    const DwellResult r = ctrl->processor().process(cube);
    const ProcessorParams& prm = ctrl->processor().params(cube.dwell.mode);
    const CfarResult c = cfar2d(r.P, prm.cfar, prm.win, prm.alpha, prm.blind, prm.notch);
    const auto g = golden::table("dwell" + std::to_string(GetParam()) + "_cfar.npy");
    ASSERT_EQ(c.ri.size(), g.rows);
    for (std::size_t i = 0; i < g.rows; ++i) {
        EXPECT_EQ(c.ri[i], static_cast<int>(g(i, 0))) << "peak " << i;
        EXPECT_EQ(c.di[i], static_cast<int>(g(i, 1))) << "peak " << i;
    }
    EXPECT_EQ(r.num_cfar, static_cast<int>(g.rows));
}

TEST_P(GoldenDwell, DetectionsMatchMatlab) {
    const DwellResult r = ctrl->processor().process(cube);
    const auto g = golden::table("dwell" + std::to_string(GetParam()) + "_dets.npy");
    ASSERT_EQ(r.dets.size(), g.rows);
    ASSERT_EQ(static_cast<int>(g.rows), static_cast<int>(meta.num("num_dets")));
    for (std::size_t i = 0; i < g.rows; ++i) {
        SCOPED_TRACE("detection " + std::to_string(i));
        const Detection& d = r.dets[i];
        EXPECT_EQ(d.rbin, static_cast<int>(g(i, 0)));
        EXPECT_EQ(d.dbin, static_cast<int>(g(i, 1)));
        EXPECT_TRUE(golden::near(d.R, g(i, 2), golden::kRel));
        EXPECT_TRUE(golden::near(d.vel, g(i, 3), 1e-12, 1e-12));
        EXPECT_TRUE(golden::near(d.snr, g(i, 4), golden::kRel * 10));
        EXPECT_TRUE(golden::near(d.az, g(i, 5), golden::kRel, 1e-9));
        EXPECT_TRUE(golden::near(d.t, g(i, 6), 1e-12));
        EXPECT_EQ(d.dwell_id, cube.dwell.id);
    }
}

INSTANTIATE_TEST_SUITE_P(Campus, GoldenDwell, ::testing::Values(1, 2));

TEST(SignalProcessor, MeanCancelerRemovesStableLeakage) {
    // a constant echo in every pulse is exactly removed; a moving one survives
    Array2<cplx> y(64, 4, cplx(0));
    for (int m = 0; m < 64; ++m) {
        y(m, 1) = cplx(100, -50);
        y(m, 2) = std::polar(real(1), static_cast<real>(2 * kPi * 0.25 * m));
    }
    const auto o = mtiFilter(y, "mean");
    for (int m = 0; m < 64; ++m) {
        EXPECT_NEAR(std::abs(o(m, 1)), 0, 1e-9);
        EXPECT_NEAR(std::abs(o(m, 2)), 1, 1e-6);
    }
    EXPECT_EQ(mtiFilter(y, "2pulse").rows, 63u);
    EXPECT_EQ(mtiFilter(y, "3pulse").rows, 62u);
}

TEST(SignalProcessor, MergeKeepsTheStrongestReport) {
    Detection a, b, c;
    a.R = 500; a.vel = 3; a.az = 10; a.snr = 50;
    b.R = 505; b.vel = 3.2; b.az = 18; b.snr = 80;   // same target, next beam
    c.R = 900; c.vel = 3; c.az = 12; c.snr = 30;     // a different target
    const auto m = mergeBeams({a, b, c}, MergeConfig{2, 2, 1.5}, 7.5, 12.7);
    ASSERT_EQ(m.size(), 2u);
    EXPECT_DOUBLE_EQ(m[0].snr, 80);
    EXPECT_DOUBLE_EQ(m[1].R, 900);
}
