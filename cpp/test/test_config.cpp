// Configuration: the key-value format written by MATLAB config.toText.
#include <gtest/gtest.h>

#include <cmath>

#include "golden.hpp"
#include "radarsim/config.hpp"

using namespace radarsim;

TEST(Config, ParsesNumbersVectorsTextAndEmpty) {
    const auto kv = KeyValueFile::parse(
        "# comment\n"
        "a.b 3\n"
        "a.v 1 -2.5 1e-3\n"
        "a.s GOCA\n"
        "a.e\n"
        "a.inf Inf\n"
        "a.ninf -Inf\n"
        "a.nan NaN\r\n");
    EXPECT_DOUBLE_EQ(kv.num("a.b"), 3);
    ASSERT_EQ(kv.vec("a.v").size(), 3u);
    EXPECT_DOUBLE_EQ(kv.vec("a.v")[1], -2.5);
    EXPECT_EQ(kv.str("a.s"), "GOCA");
    EXPECT_TRUE(kv.isEmpty("a.e"));
    EXPECT_DOUBLE_EQ(kv.num("a.e", 7), 7);
    EXPECT_TRUE(std::isinf(kv.num("a.inf")) && kv.num("a.inf") > 0);
    EXPECT_TRUE(std::isinf(kv.num("a.ninf")) && kv.num("a.ninf") < 0);
    EXPECT_TRUE(std::isnan(kv.num("a.nan")));
    EXPECT_THROW(kv.str("missing"), std::runtime_error);
}

TEST(Config, ReadsTheCampusRadar) {
    REQUIRE_GOLDEN();
    const RadarConfig c = golden::config();
    EXPECT_EQ(c.modes.size(), 2u);
    ASSERT_TRUE(c.modes.count("search"));
    const ModeConfig& m = c.modes.at("search");
    EXPECT_EQ(m.type, "LFM");
    EXPECT_EQ(m.pulses, 1024);
    EXPECT_DOUBLE_EQ(m.B, 15e6);
    EXPECT_GT(m.rx_window, 0);
    EXPECT_EQ(c.assign.at("search"), "search");
    EXPECT_EQ(c.proc.mti, "mean");
    EXPECT_EQ(c.proc.cfar.type, "GOCA");
    EXPECT_EQ(c.proc.cfar.ref[0], 8);
    EXPECT_EQ(c.sched.revisit, "none");
    EXPECT_DOUBLE_EQ(c.sched.dwell_slot, 0.1);
    EXPECT_EQ(c.track.filter, "imm");
    EXPECT_FALSE(c.hw.blanking);
    EXPECT_EQ(c.hw.ant_cal.size(), static_cast<std::size_t>(golden::kv("radar.cfg").num("hw.ant.cal_rows")));
    double bw, km;
    c.hw.calAt(0, bw, km);
    EXPECT_NEAR(bw, c.hw.beamwidth, 1e-9);
    EXPECT_NEAR(km, c.hw.km, 1e-9);
}
