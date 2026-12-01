// RadarSim C++ port: the radar computer's main loop (MATLAB RadarController).
//
// One frame: a search segment (beams_per_segment dwells, detections merged across beams,
// then the track update), dedicated revisit dwells for confirmed tracks unless the radar
// tracks while scanning, then deletion of tracks with too many misses. Every dwell occupies
// max(CPI, sched.dwell_slot) of radar time: on the campus radar a 100 ms slot, the 10 Hz
// dwell clock of docs/cpp_port.md. Home-on-jam is not ported.
#pragma once

#include <map>
#include <memory>
#include <string>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/frontend.hpp"
#include "radarsim/scheduler.hpp"
#include "radarsim/signal_processor.hpp"
#include "radarsim/tracker.hpp"
#include "radarsim/waveform.hpp"

namespace radarsim {

struct Frame {
    double t0 = 0, t1 = 0;
    std::vector<DwellResult> dwells;
    std::vector<bool> hit;                 // per dwell: a track dwell that updated its track
    std::vector<Detection> search_dets;    // after the beam merge
    std::vector<double> search_beams;
};

class RadarController {
public:
    explicit RadarController(const RadarConfig& cfg);

    void calibrate(FrontEnd& fe);
    Frame runFrame(FrontEnd& fe, double& t);

    const RadarConfig& config() const { return cfg_; }
    const std::map<std::string, Waveform>& waveforms() const { return modes_; }
    SignalProcessor& processor() { return *proc_; }
    Scheduler& scheduler() { return *sched_; }
    TrackManager& tracker() { return *tm_; }

private:
    DwellResult executeDwell(FrontEnd& fe, const std::string& type, double az, double& t, int track_id = -1);

    RadarConfig cfg_;
    std::map<std::string, Waveform> modes_;
    std::unique_ptr<SignalProcessor> proc_;
    std::unique_ptr<Scheduler> sched_;
    std::unique_ptr<TrackManager> tm_;
};

}  // namespace radarsim
