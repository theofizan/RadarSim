// Waveform design, CFAR thresholds and the search raster against MATLAB.
#include <gtest/gtest.h>

#include "golden.hpp"
#include "radarsim/cfar.hpp"
#include "radarsim/scheduler.hpp"
#include "radarsim/waveform.hpp"

using namespace radarsim;

namespace {

void expectComplexNear(const std::vector<std::complex<double>>& a, const std::vector<std::complex<double>>& b,
                       double tol) {
    ASSERT_EQ(a.size(), b.size());
    double mx = 0;
    for (const auto& v : b) mx = std::max(mx, std::abs(v));
    for (std::size_t i = 0; i < a.size(); ++i) EXPECT_LE(std::abs(a[i] - b[i]), tol * mx) << "element " << i;
}

}  // namespace

TEST(Waveform, DesignMatchesMatlab) {
    REQUIRE_GOLDEN();
    const RadarConfig cfg = golden::config();
    for (const auto& kv : cfg.modes) {
        SCOPED_TRACE(kv.first);
        const Waveform wf = design(kv.second, cfg.hw);
        const auto d = golden::kv("design_" + kv.first + ".cfg");
        EXPECT_EQ(wf.taper, d.str("taper"));
        EXPECT_EQ(wf.M, static_cast<int>(d.num("M")));
        EXPECT_EQ(wf.num_samples, static_cast<int>(d.num("num_samples")));
        EXPECT_EQ(wf.num_tx, static_cast<int>(d.num("num_tx")));
        EXPECT_EQ(wf.Nfft, static_cast<int>(d.num("Nfft")));
        EXPECT_EQ(wf.cfar_step, static_cast<int>(d.num("cfar_step")));
        for (const char* k : {"PRI", "duration", "dR", "R_amb", "R_max", "R_blind", "v_unamb", "v_res", "pc_gain"}) {
            const double v = std::string(k) == "PRI" ? wf.PRI : std::string(k) == "duration" ? wf.duration
                           : std::string(k) == "dR" ? wf.dR : std::string(k) == "R_amb" ? wf.R_amb
                           : std::string(k) == "R_max" ? wf.R_max : std::string(k) == "R_blind" ? wf.R_blind
                           : std::string(k) == "v_unamb" ? wf.v_unamb : std::string(k) == "v_res" ? wf.v_res
                           : wf.pc_gain;
            EXPECT_TRUE(golden::near(v, d.num(k), 1e-12)) << k;
        }
        EXPECT_TRUE(golden::near(wf.psl, d.num("psl"), 1e-9));
        expectComplexNear(wf.tx, loadNpy(golden::path("wf_" + kv.first + "_tx.npy")).asComplex(), 1e-12);
        expectComplexNear(wf.ref, loadNpy(golden::path("wf_" + kv.first + "_ref.npy")).asComplex(), 1e-12);
        std::vector<std::complex<double>> H(wf.H.begin(), wf.H.end());
        expectComplexNear(H, loadNpy(golden::path("wf_" + kv.first + "_H.npy")).asComplex(),
                          sizeof(real) == 4 ? 1e-6 : 1e-12);
        const auto vel = loadNpy(golden::path("wf_" + kv.first + "_vel.npy")).asDouble();
        ASSERT_EQ(vel.size(), wf.vel.size());
        for (std::size_t i = 0; i < vel.size(); ++i) EXPECT_TRUE(golden::near(wf.vel[i], vel[i], 1e-12, 1e-12));
        EXPECT_TRUE(golden::near(cfarAlpha(cfg.proc.cfar, wf.cfar_step, wf.M, cfg.proc.mti), d.num("alpha"), 1e-9));
    }
}

TEST(Cfar, AlphaOfEveryTypeMatchesMatlab) {
    REQUIRE_GOLDEN();
    const RadarConfig cfg = golden::config();
    const Waveform wf = design(cfg.modes.at(cfg.assign.at("search")), cfg.hw);
    const auto a = golden::kv("cfar_alpha.cfg");
    for (const char* type : {"CA", "GOCA", "SOCA", "OS"}) {
        CfarConfig c = cfg.proc.cfar;
        c.type = type;
        EXPECT_TRUE(golden::near(cfarAlpha(c, wf.cfar_step, wf.M, cfg.proc.mti), a.num(type), 1e-9)) << type;
    }
}

TEST(Cfar, WindowShape) {
    CfarConfig c;
    c.guard = {2, 1};
    c.ref = {8, 2};
    const CfarWindow w = cfarWindow(c, 3);
    EXPECT_EQ(w.L, 2 + 8 * 3);
    EXPECT_EQ(w.w, 3);
    // 16 reference rows of 7 Doppler cells, plus the CUT row's Doppler cells outside the guard
    EXPECT_EQ(w.count(), 16 * 7 + 2 * 2);
    EXPECT_EQ(w.before.size(), w.after.size());
    EXPECT_EQ(w.mask(w.L, w.w), 0);
}

TEST(Scheduler, SearchRasterAndDwellClockMatchMatlab) {
    REQUIRE_GOLDEN();
    const RadarConfig cfg = golden::config();
    std::map<std::string, Waveform> modes;
    for (const auto& kv : cfg.modes) modes.emplace(kv.first, design(kv.second, cfg.hw));
    Scheduler s(cfg, modes);
    const auto az = loadNpy(golden::path("search_az.npy")).asDouble();
    ASSERT_EQ(s.searchAz().size(), az.size());
    for (std::size_t i = 0; i < az.size(); ++i) EXPECT_NEAR(s.searchAz()[i], az[i], 1e-9);
    const DwellRequest dw = s.makeDwell("search", 0, 1.0);
    EXPECT_DOUBLE_EQ(dw.duration, std::max(modes.at("search").duration, cfg.sched.dwell_slot));
    EXPECT_EQ(dw.mode, cfg.assign.at("search"));
    const auto seg = s.nextSearchSegment();
    EXPECT_EQ(static_cast<int>(seg.size()), cfg.sched.beams_per_segment);
}
