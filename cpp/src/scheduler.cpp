#include "radarsim/scheduler.hpp"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <stdexcept>

namespace radarsim {

Scheduler::Scheduler(const RadarConfig& cfg, const std::map<std::string, Waveform>& modes)
    : cfg_(cfg.sched), assign_(cfg.assign) {
    for (const auto& kv : modes) cpi_[kv.first] = kv.second.duration;
    const double s = cfg_.beam_spacing > 0 ? cfg_.beam_spacing : cfg.hw.beamwidth;
    const double a = cfg_.search_sector[0], b = cfg_.search_sector[1];
    // MATLAB a:s:b, with its tolerance on the last element
    const auto n = static_cast<long>(std::floor((b - a) / s * (1 + 1e-12) + 1e-10)) + 1;
    for (long k = 0; k < n; ++k) search_az_.push_back(a + k * s);
}

std::vector<double> Scheduler::nextSearchSegment() {
    const std::size_t n = search_az_.size();
    std::vector<double> az;
    for (int k = 0; k < cfg_.beams_per_segment; ++k) az.push_back(search_az_[(beam_ + k) % n]);
    beam_ = (beam_ + cfg_.beams_per_segment) % n;
    return az;
}

const std::string& Scheduler::modeFor(const std::string& dwell_type) const {
    auto it = assign_.find(dwell_type);
    if (it == assign_.end()) throw std::out_of_range("no waveform assigned to " + dwell_type + " dwells");
    return it->second;
}

DwellRequest Scheduler::makeDwell(const std::string& type, double az, double t, int track_id) {
    DwellRequest dw;
    dw.id = ++num_dwells_;
    dw.type = type;
    dw.az = az;
    dw.t0 = t;
    dw.mode = modeFor(type);
    dw.freq_offset = 0;   // frequency agility not ported
    dw.track_id = track_id;
    dw.duration = std::max(cpi_.at(dw.mode), cfg_.dwell_slot);
    return dw;
}

DwellRequest Scheduler::makeCalDwell(const std::string& mode, double t) {
    DwellRequest dw;
    dw.id = ++num_dwells_;
    dw.type = "cal";
    dw.az = 0;
    dw.t0 = t;
    dw.mode = mode;
    dw.duration = std::max(cpi_.at(mode), cfg_.dwell_slot);
    return dw;
}

bool Scheduler::canPoint(double az) const { return std::abs(az) <= cfg_.max_track_az; }

std::vector<int> Scheduler::selectRevisits(std::vector<int> ids, std::vector<double> age,
                                           const std::vector<double>& sig_bw) const {
    if (cfg_.revisit == "adaptive") {
        std::vector<int> i2;
        std::vector<double> a2;
        for (std::size_t k = 0; k < ids.size(); ++k) {
            if (sig_bw[k] > cfg_.revisit_sigma || age[k] >= cfg_.max_revisit_interval) {
                i2.push_back(ids[k]);
                a2.push_back(age[k]);
            }
        }
        ids = i2;
        age = a2;
    }
    if (static_cast<int>(ids.size()) > cfg_.max_track_dwells) {
        std::vector<std::size_t> order(ids.size());
        std::iota(order.begin(), order.end(), 0);
        std::stable_sort(order.begin(), order.end(), [&](std::size_t x, std::size_t y) { return age[x] > age[y]; });
        std::vector<int> out;
        for (int k = 0; k < cfg_.max_track_dwells; ++k) out.push_back(ids[order[k]]);
        return out;
    }
    return ids;
}

}  // namespace radarsim
