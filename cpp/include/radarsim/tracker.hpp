// RadarSim C++ port: tracking (MATLAB tracker.*), always in double precision.
//
// Constant velocity Kalman filter in x/y (Joseph form update), an interacting multiple model
// of two constant velocity models, polar measurements converted to x/y, nearest neighbor
// association in a chi-square gate, M-of-N style confirmation and miss-count deletion,
// track while scan (sched.revisit "none") or dedicated track dwells.
#pragma once

#include <deque>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/types.hpp"

namespace radarsim {

void kfPredict(Vec4& x, Mat4& P, double dt, double q);
void kfUpdate(Vec4& x, Mat4& P, const Vec2& z, const Mat2& Rm);
double gateDistance(const Vec4& x, const Mat4& P, const Vec2& z, const Mat2& Rm);
void polarMeasurement(double R, double az_deg, double sigma_R, double sigma_az_deg, Vec2& z, Mat2& Rm);
double azimuthSigma(double snr, double beamwidth, double km, double floor_deg);
void immPredict(Track& trk, double t, const Vec2& q, const Mat2& Pt);
void immUpdate(Track& trk, const Vec2& z, const Mat2& Rm);

class TrackManager {
public:
    TrackManager(const TrackConfig& cfg, const HardwareConfig& hw, bool track_while_scan);

    // search detections (after beam merge) and the beams searched since the last call
    void searchUpdate(std::vector<Detection> dets, const std::vector<double>& beam_az);
    // predicted state of an active track at time t
    void predict(int id, double t, Vec4& x, Mat4& P, double& R, double& az) const;
    bool trackDwellUpdate(int id, const std::vector<Detection>& dets);
    void miss(int id);
    void prune();

    const std::vector<Track>& tracks() const { return tracks_; }
    const std::deque<Track>& deleted() const { return dead_; }
    std::vector<int> confirmedIds(std::vector<double>* t_last = nullptr) const;

private:
    std::size_t index(int id) const;
    void measurement(const Detection& d, Vec2& z, Mat2& Rm) const;
    Track predictTrack(Track trk, double t) const;
    Track correct(Track trk, double t, const Vec2& z, const Mat2& Rm) const;
    Track initiate(const Detection& d, const Vec2& z, const Mat2& Rm);

    TrackConfig cfg_;
    double beamwidth_;
    double km_;
    bool tws_;
    Vec2 imm_q_;
    Mat2 imm_Pt_;
    int next_id_ = 1;
    std::vector<Track> tracks_;
    std::deque<Track> dead_;
};

}  // namespace radarsim
