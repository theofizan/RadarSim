#include "radarsim/config.hpp"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <fstream>
#include <limits>
#include <sstream>
#include <stdexcept>

namespace radarsim {

namespace {

std::string trim(const std::string& s) {
    const auto b = s.find_first_not_of(" \t\r\n");
    if (b == std::string::npos) return "";
    const auto e = s.find_last_not_of(" \t\r\n");
    return s.substr(b, e - b + 1);
}

int toInt(double v) {
    if (std::isinf(v)) return v > 0 ? (1 << 30) : -(1 << 30);
    return static_cast<int>(std::lround(v));
}

}  // namespace

KeyValueFile KeyValueFile::load(const std::string& path) {
    std::ifstream f(path);
    if (!f) throw std::runtime_error("cannot open " + path);
    std::stringstream ss;
    ss << f.rdbuf();
    return parse(ss.str());
}

KeyValueFile KeyValueFile::parse(const std::string& text) {
    KeyValueFile kv;
    std::istringstream in(text);
    std::string line;
    while (std::getline(in, line)) {
        line = trim(line);
        if (line.empty() || line[0] == '#') continue;
        const auto sp = line.find_first_of(" \t");
        if (sp == std::string::npos) {
            kv.values_[line] = "";
        } else {
            kv.values_[line.substr(0, sp)] = trim(line.substr(sp + 1));
        }
    }
    return kv;
}

bool KeyValueFile::has(const std::string& key) const { return values_.count(key) > 0; }

bool KeyValueFile::isEmpty(const std::string& key) const {
    auto it = values_.find(key);
    return it == values_.end() || it->second.empty();
}

std::string KeyValueFile::str(const std::string& key) const {
    auto it = values_.find(key);
    if (it == values_.end()) throw std::runtime_error("missing key " + key);
    return it->second;
}

double KeyValueFile::num(const std::string& key) const {
    const auto v = vec(key);
    if (v.empty()) throw std::runtime_error("empty value for " + key);
    return v.front();
}

double KeyValueFile::num(const std::string& key, double fallback) const {
    if (isEmpty(key)) return fallback;
    return num(key);
}

std::vector<double> KeyValueFile::vec(const std::string& key) const {
    std::istringstream in(str(key));
    std::vector<double> out;
    std::string tok;
    while (in >> tok) {
        char* end = nullptr;
        const double v = std::strtod(tok.c_str(), &end);   // also reads Inf, -Inf, NaN
        if (end == tok.c_str()) throw std::runtime_error("not a number in " + key + ": " + tok);
        out.push_back(v);
    }
    return out;
}

std::vector<std::string> KeyValueFile::keysWithPrefix(const std::string& prefix) const {
    std::vector<std::string> keys;
    for (const auto& kv : values_) {
        if (kv.first.compare(0, prefix.size(), prefix) == 0) keys.push_back(kv.first);
    }
    return keys;
}

void HardwareConfig::calAt(double scan, double& bw, double& km_out) const {
    if (ant_cal.empty()) {
        bw = beamwidth;
        km_out = km;
        return;
    }
    if (ant_cal.size() == 1) {
        bw = ant_cal[0][1];
        km_out = ant_cal[0][2];
        return;
    }
    // interp1(..., 'linear', 'extrap') on rows sorted by scan
    std::size_t i = 0;
    while (i + 2 < ant_cal.size() && scan > ant_cal[i + 1][0]) ++i;
    const auto& a = ant_cal[i];
    const auto& b = ant_cal[i + 1];
    const double f = (scan - a[0]) / (b[0] - a[0]);
    bw = a[1] + f * (b[1] - a[1]);
    km_out = a[2] + f * (b[2] - a[2]);
}

RadarConfig RadarConfig::fromFile(const std::string& path) {
    return fromKeyValues(KeyValueFile::load(path));
}

RadarConfig RadarConfig::fromKeyValues(const KeyValueFile& kv) {
    RadarConfig c;

    auto& hw = c.hw;
    hw.c = kv.num("hw.c", 299792458.0);
    hw.fc = kv.has("hw.fc") ? kv.num("hw.fc") : kv.num("radar.fc");
    hw.fs = kv.has("hw.fs") ? kv.num("hw.fs") : kv.num("radar.fs");
    hw.lambda = kv.num("hw.lambda", hw.c / hw.fc);
    hw.dR = kv.num("hw.dR", hw.c / (2 * hw.fs));
    hw.beamwidth = kv.num("hw.beamwidth", kv.num("radar.beamwidth", 3));
    hw.km = kv.num("hw.km", kv.num("radar.km", 1.6));
    hw.blanking = kv.num("hw.blanking", kv.num("radar.blanking", 1)) != 0;
    if (kv.has("hw.ant.cal")) {
        const auto v = kv.vec("hw.ant.cal");
        for (std::size_t i = 0; i + 2 < v.size(); i += 3) hw.ant_cal.push_back({v[i], v[i + 1], v[i + 2]});
    }

    for (const auto& key : kv.keysWithPrefix("waveform.modes.")) {
        const auto rest = key.substr(std::string("waveform.modes.").size());
        const auto dot = rest.find('.');
        if (dot == std::string::npos) continue;
        const auto name = rest.substr(0, dot);
        if (c.modes.count(name)) continue;
        const std::string p = "waveform.modes." + name + ".";
        ModeConfig m;
        m.name = name;
        m.type = kv.str(p + "type");
        m.tau = kv.num(p + "tau");
        m.B = kv.num(p + "B");
        m.PRF = kv.vec(p + "PRF");
        m.pulses = toInt(kv.num(p + "pulses"));
        if (kv.has(p + "phase_code")) m.phase_code = kv.str(p + "phase_code");
        m.num_chips = toInt(kv.num(p + "num_chips", 16));
        if (kv.has(p + "taper")) m.taper = kv.str(p + "taper");
        m.rx_window = kv.num(p + "rx_window", 0);
        c.modes[name] = m;
    }
    for (const auto& key : kv.keysWithPrefix("waveform.assign.")) {
        c.assign[key.substr(std::string("waveform.assign.").size())] = kv.str(key);
    }

    auto& pr = c.proc;
    pr.mti = kv.str("proc.mti");
    pr.notch_v = kv.num("proc.notch_v", 0);
    pr.cfar.type = kv.str("proc.cfar.type");
    pr.cfar.pfa = kv.num("proc.cfar.pfa");
    const auto g = kv.vec("proc.cfar.guard");
    const auto r = kv.vec("proc.cfar.ref");
    pr.cfar.guard = {toInt(g.at(0)), toInt(g.at(1))};
    pr.cfar.ref = {toInt(r.at(0)), toInt(r.at(1))};
    pr.cfar.os_rank = kv.num("proc.cfar.os_rank", 0.75);
    pr.doppler_sidelobe_dB = kv.num("proc.doppler_sidelobe_dB", -40);
    pr.blank_margin_dB = kv.num("proc.blank_margin_dB", 6);
    pr.merge.range_bins = kv.num("proc.merge.range_bins", 2);
    pr.merge.vel = kv.num("proc.merge.vel", 10);
    pr.merge.beamwidths = kv.num("proc.merge.beamwidths", 1.5);

    auto& s = c.sched;
    const auto sec = kv.vec("sched.search_sector");
    s.search_sector = {sec.at(0), sec.at(1)};
    s.beam_spacing = kv.num("sched.beam_spacing", 0);
    s.beams_per_segment = toInt(kv.num("sched.beams_per_segment", 8));
    s.dwell_slot = kv.num("sched.dwell_slot", 0);
    s.max_track_az = kv.num("sched.max_track_az", 60);
    s.max_track_dwells = toInt(kv.num("sched.max_track_dwells", std::numeric_limits<double>::infinity()));
    s.revisit = kv.str("sched.revisit");
    s.revisit_sigma = kv.num("sched.revisit_sigma", 0.3);
    s.max_revisit_interval = kv.num("sched.max_revisit_interval", 1);

    auto& t = c.track;
    t.filter = kv.str("track.filter");
    t.q = kv.num("track.q");
    t.imm_q_high = kv.num("track.imm_q_high", 40);
    if (kv.has("track.imm_switch")) {
        const auto w = kv.vec("track.imm_switch");
        t.imm_switch = {w.at(0), w.at(1)};
    }
    t.sigma_R = kv.num("track.sigma_R");
    t.min_sigma_az = kv.num("track.min_sigma_az", 0.02);
    t.gate = kv.num("track.gate");
    t.confirm_hits = toInt(kv.num("track.confirm_hits"));
    t.max_miss_tentative = toInt(kv.num("track.max_miss_tentative"));
    t.max_miss_confirmed = toInt(kv.num("track.max_miss_confirmed"));
    const double keep = kv.num("track.keep_deleted", 100);
    t.keep_deleted = std::isinf(keep) ? 100 : toInt(keep);
    t.doppler_init = kv.num("track.doppler_init", 1) != 0;
    t.init_vel_sigma = kv.num("track.init_vel_sigma", 50);
    return c;
}

}  // namespace radarsim
