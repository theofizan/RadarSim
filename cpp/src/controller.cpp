#include "radarsim/controller.hpp"

#include <algorithm>
#include <cmath>

namespace radarsim {

RadarController::RadarController(const RadarConfig& cfg) : cfg_(cfg) {
    for (const auto& kv : cfg.modes) modes_.emplace(kv.first, design(kv.second, cfg.hw));
    proc_ = std::make_unique<SignalProcessor>(cfg_, modes_);
    sched_ = std::make_unique<Scheduler>(cfg_, modes_);
    tm_ = std::make_unique<TrackManager>(cfg_.track, cfg_.hw, cfg_.sched.revisit == "none");
}

void RadarController::calibrate(FrontEnd& fe) {
    for (const auto& kv : modes_) {
        const DwellRequest dw = sched_->makeCalDwell(kv.first, 0);
        proc_->calibrate(fe.noiseOnly(dw, kv.second));
    }
}

DwellResult RadarController::executeDwell(FrontEnd& fe, const std::string& type, double az, double& t, int track_id) {
    const DwellRequest dw = sched_->makeDwell(type, az, t, track_id);
    DwellResult r = proc_->process(fe.transmitReceive(dw, modes_.at(dw.mode)));
    t += dw.duration;
    return r;
}

Frame RadarController::runFrame(FrontEnd& fe, double& t) {
    Frame f;
    f.t0 = t;

    // search segment
    f.search_beams = sched_->nextSearchSegment();
    std::vector<Detection> seg;
    for (double az : f.search_beams) {
        f.dwells.push_back(executeDwell(fe, "search", az, t));
        f.hit.push_back(false);
        const auto& d = f.dwells.back().dets;
        seg.insert(seg.end(), d.begin(), d.end());
    }
    f.search_dets = mergeBeams(seg, cfg_.proc.merge, cfg_.hw.dR, cfg_.hw.beamwidth);
    tm_->searchUpdate(f.search_dets, f.search_beams);

    // track revisits (none when tracking while scanning)
    if (cfg_.sched.revisit != "none") {
        std::vector<double> t_last;
        const auto ids = tm_->confirmedIds(&t_last);
        std::vector<double> age(ids.size()), sig_bw(ids.size());
        for (std::size_t i = 0; i < ids.size(); ++i) {
            Vec4 x;
            Mat4 P;
            double R, az;
            tm_->predict(ids[i], t, x, P, R, az);
            // largest eigenvalue of the 2 x 2 position covariance
            const double a = P[0], b = P[2], d = P[10];
            const double lmax = 0.5 * (a + d) + std::sqrt(0.25 * (a - d) * (a - d) + b * b);
            sig_bw[i] = std::sqrt(std::max(lmax, 0.0)) / std::max(R, 1.0) * 180 / kPi / cfg_.hw.beamwidth;
            age[i] = t - t_last[i];
        }
        for (int id : sched_->selectRevisits(ids, age, sig_bw)) {
            Vec4 x;
            Mat4 P;
            double R, az;
            tm_->predict(id, t, x, P, R, az);
            if (!sched_->canPoint(az)) {
                tm_->miss(id);
                continue;
            }
            f.dwells.push_back(executeDwell(fe, "track", az, t, id));
            f.hit.push_back(tm_->trackDwellUpdate(id, f.dwells.back().dets));
        }
    }

    tm_->prune();
    f.t1 = t;
    return f;
}

}  // namespace radarsim
