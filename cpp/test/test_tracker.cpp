// Beam merge and the track manager, replayed segment by segment against MATLAB.
#include <gtest/gtest.h>

#include <fstream>

#include "golden.hpp"
#include "radarsim/signal_processor.hpp"
#include "radarsim/tracker.hpp"

using namespace radarsim;

namespace {

bool segmentsAvailable() { return std::ifstream(golden::path("seg_tracks.npy")).good(); }

int numSegments(const golden::Table& beams) { return static_cast<int>(beams.rows); }

std::vector<double> beamsOf(const golden::Table& beams, int s) {
    std::vector<double> b;
    for (std::size_t j = 0; j < beams.cols; ++j) b.push_back(beams(s, j));
    return b;
}

}  // namespace

TEST(Merge, EverySegmentMatchesMatlab) {
    REQUIRE_GOLDEN();
    if (!segmentsAvailable()) GTEST_SKIP() << "segments not exported (frames with track dwells)";
    const RadarConfig cfg = golden::config();
    const auto beams = golden::table("seg_beams.npy");
    const auto raw = golden::table("seg_raw.npy");
    const auto merged = golden::table("seg_merged.npy");
    for (int s = 0; s < numSegments(beams); ++s) {
        SCOPED_TRACE("segment " + std::to_string(s));
        const auto m = mergeBeams(golden::detections(raw, s), cfg.proc.merge, cfg.hw.dR, cfg.hw.beamwidth);
        const auto g = golden::detections(merged, s);
        ASSERT_EQ(m.size(), g.size());
        for (std::size_t i = 0; i < g.size(); ++i) {
            EXPECT_EQ(m[i].dwell_id, g[i].dwell_id);
            EXPECT_EQ(m[i].rbin, g[i].rbin);
            EXPECT_EQ(m[i].dbin, g[i].dbin);
        }
    }
}

TEST(TrackManager, ReplayMatchesMatlabEverySegment) {
    REQUIRE_GOLDEN();
    if (!segmentsAvailable()) GTEST_SKIP() << "segments not exported (frames with track dwells)";
    const RadarConfig cfg = golden::config();
    const auto beams = golden::table("seg_beams.npy");
    const auto merged = golden::table("seg_merged.npy");
    const auto tracks = golden::table("seg_tracks.npy");
    TrackManager tm(cfg.track, cfg.hw, cfg.sched.revisit == "none");
    int checked = 0, confirmed = 0;
    for (int s = 0; s < numSegments(beams); ++s) {
        tm.searchUpdate(golden::detections(merged, s), beamsOf(beams, s));
        tm.prune();
        std::vector<std::size_t> rows;
        for (std::size_t i = 0; i < tracks.rows; ++i) {
            if (static_cast<int>(tracks(i, 0)) == s) rows.push_back(i);
        }
        SCOPED_TRACE("segment " + std::to_string(s));
        ASSERT_EQ(tm.tracks().size(), rows.size());
        for (std::size_t k = 0; k < rows.size(); ++k) {
            const Track& t = tm.tracks()[k];
            const std::size_t i = rows[k];
            SCOPED_TRACE("track " + std::to_string(t.id));
            ASSERT_EQ(t.id, static_cast<int>(tracks(i, 1)));
            EXPECT_TRUE(golden::near(t.t, tracks(i, 2), 1e-12));
            EXPECT_EQ(t.hits, static_cast<int>(tracks(i, 3)));
            EXPECT_EQ(t.misses, static_cast<int>(tracks(i, 4)));
            EXPECT_EQ(t.confirmed, tracks(i, 5) != 0);
            for (int j = 0; j < 4; ++j) EXPECT_TRUE(golden::near(t.x[j], tracks(i, 7 + j), 1e-8, 1e-8)) << "x" << j;
            double pscale = 0;
            for (int j = 0; j < 16; ++j) pscale = std::max(pscale, std::abs(tracks(i, 11 + j)));
            for (int j = 0; j < 16; ++j) {
                EXPECT_TRUE(golden::near(t.P[j], tracks(i, 11 + j), 1e-8, 1e-10 * pscale)) << "P" << j;
            }
            if (t.has_imm) {
                EXPECT_TRUE(golden::near(t.imm.mu[0], tracks(i, 27), 1e-8, 1e-12));
                EXPECT_TRUE(golden::near(t.imm.mu[1], tracks(i, 28), 1e-8, 1e-12));
            }
            ++checked;
            confirmed += t.confirmed;
        }
    }
    EXPECT_GT(checked, 0);
    EXPECT_GT(confirmed, 0) << "the campus run should confirm tracks";
}

TEST(Kalman, PredictAndUpdateKeepCovarianceSymmetric) {
    Vec4 x{100, 1, 200, -2};
    Mat4 P{};
    for (int i = 0; i < 4; ++i) P[i * 4 + i] = 25;
    kfPredict(x, P, 0.5, 2);
    EXPECT_DOUBLE_EQ(x[0], 100.5);
    EXPECT_DOUBLE_EQ(x[2], 199);
    Vec2 z;
    Mat2 Rm;
    polarMeasurement(std::hypot(101.0, 199.0), std::atan2(101.0, 199.0) * 180 / kPi, 3, 0.5, z, Rm);
    EXPECT_NEAR(z[0], 101, 1e-9);
    EXPECT_NEAR(z[1], 199, 1e-9);
    const double d2 = gateDistance(x, P, z, Rm);
    EXPECT_GT(d2, 0);
    kfUpdate(x, P, z, Rm);
    for (int i = 0; i < 4; ++i) {
        for (int j = 0; j < 4; ++j) EXPECT_NEAR(P[i * 4 + j], P[j * 4 + i], 1e-9);
        EXPECT_GT(P[i * 4 + i], 0);
    }
    EXPECT_LT(gateDistance(x, P, z, Rm), d2);
}
