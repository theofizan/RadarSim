// RadarSim C++ port: scheduler (MATLAB scheduler.Scheduler) and waveform assignment.
#pragma once

#include <map>
#include <string>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/types.hpp"
#include "radarsim/waveform.hpp"

namespace radarsim {

class Scheduler {
public:
    Scheduler(const RadarConfig& cfg, const std::map<std::string, Waveform>& modes);

    const std::vector<double>& searchAz() const { return search_az_; }
    std::vector<double> nextSearchSegment();
    // dwell request; its duration is max(CPI, sched.dwell_slot): the fixed dwell clock
    DwellRequest makeDwell(const std::string& type, double az, double t, int track_id = -1);
    DwellRequest makeCalDwell(const std::string& mode, double t);
    bool canPoint(double az) const;
    // confirmed tracks to revisit: age = time since last update (s), sig_bw = predicted angle
    // sigma in beamwidths
    std::vector<int> selectRevisits(std::vector<int> ids, std::vector<double> age, const std::vector<double>& sig_bw) const;
    const std::string& modeFor(const std::string& dwell_type) const;

private:
    SchedConfig cfg_;
    std::map<std::string, std::string> assign_;
    std::map<std::string, double> cpi_;   // mode -> CPI (s)
    std::vector<double> search_az_;
    std::size_t beam_ = 0;
    int num_dwells_ = 0;
};

}  // namespace radarsim
