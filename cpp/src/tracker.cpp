#include "radarsim/tracker.hpp"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <stdexcept>

namespace radarsim {

namespace {

constexpr double kDeg = kPi / 180;

// position rows of the state: H = [1 0 0 0; 0 0 1 0]
constexpr int kPos[2] = {0, 2};

Mat2 inv2(const Mat2& S) {
    const double det = S[0] * S[3] - S[1] * S[2];
    return {S[3] / det, -S[1] / det, -S[2] / det, S[0] / det};
}

Mat2 innovationCov(const Mat4& P, const Mat2& Rm) {
    Mat2 S;
    for (int i = 0; i < 2; ++i) {
        for (int j = 0; j < 2; ++j) S[i * 2 + j] = P[kPos[i] * 4 + kPos[j]] + Rm[i * 2 + j];
    }
    return S;
}

Mat4 matmul(const Mat4& A, const Mat4& B) {
    Mat4 C{};
    for (int i = 0; i < 4; ++i) {
        for (int k = 0; k < 4; ++k) {
            const double a = A[i * 4 + k];
            for (int j = 0; j < 4; ++j) C[i * 4 + j] += a * B[k * 4 + j];
        }
    }
    return C;
}

Mat4 transpose(const Mat4& A) {
    Mat4 T;
    for (int i = 0; i < 4; ++i) {
        for (int j = 0; j < 4; ++j) T[j * 4 + i] = A[i * 4 + j];
    }
    return T;
}

double sind(double a) { return std::sin(a * kDeg); }
double cosd(double a) { return std::cos(a * kDeg); }

}  // namespace

void kfPredict(Vec4& x, Mat4& P, double dt, double q) {
    Mat4 F{};
    for (int i = 0; i < 4; ++i) F[i * 4 + i] = 1;
    F[0 * 4 + 1] = dt;
    F[2 * 4 + 3] = dt;
    const Vec4 x0 = x;
    for (int i = 0; i < 4; ++i) {
        x[i] = 0;
        for (int j = 0; j < 4; ++j) x[i] += F[i * 4 + j] * x0[j];
    }
    P = matmul(matmul(F, P), transpose(F));
    const double q2 = q * q;
    const double Q[4] = {q2 * dt * dt * dt / 3, q2 * dt * dt / 2, q2 * dt * dt / 2, q2 * dt};
    for (int b = 0; b < 4; b += 2) {
        P[(b + 0) * 4 + b + 0] += Q[0];
        P[(b + 0) * 4 + b + 1] += Q[1];
        P[(b + 1) * 4 + b + 0] += Q[2];
        P[(b + 1) * 4 + b + 1] += Q[3];
    }
}

void kfUpdate(Vec4& x, Mat4& P, const Vec2& z, const Mat2& Rm) {
    const Mat2 Si = inv2(innovationCov(P, Rm));
    // K = P H' S^-1 (4 x 2)
    double K[8];
    for (int i = 0; i < 4; ++i) {
        const double a = P[i * 4 + kPos[0]], b = P[i * 4 + kPos[1]];
        K[i * 2 + 0] = a * Si[0] + b * Si[2];
        K[i * 2 + 1] = a * Si[1] + b * Si[3];
    }
    const double nu[2] = {z[0] - x[0], z[1] - x[2]};
    for (int i = 0; i < 4; ++i) x[i] += K[i * 2] * nu[0] + K[i * 2 + 1] * nu[1];
    // Joseph form: (I - K H) P (I - K H)' + K R K'
    Mat4 A{};
    for (int i = 0; i < 4; ++i) {
        A[i * 4 + i] = 1;
        A[i * 4 + kPos[0]] -= K[i * 2 + 0];
        A[i * 4 + kPos[1]] -= K[i * 2 + 1];
    }
    Mat4 Pn = matmul(matmul(A, P), transpose(A));
    for (int i = 0; i < 4; ++i) {
        for (int j = 0; j < 4; ++j) {
            double s = 0;
            for (int a = 0; a < 2; ++a) {
                for (int b = 0; b < 2; ++b) s += K[i * 2 + a] * Rm[a * 2 + b] * K[j * 2 + b];
            }
            Pn[i * 4 + j] += s;
        }
    }
    P = Pn;
}

double gateDistance(const Vec4& x, const Mat4& P, const Vec2& z, const Mat2& Rm) {
    const Mat2 Si = inv2(innovationCov(P, Rm));
    const double n0 = z[0] - x[0], n1 = z[1] - x[2];
    return n0 * (Si[0] * n0 + Si[1] * n1) + n1 * (Si[2] * n0 + Si[3] * n1);
}

void polarMeasurement(double R, double az, double sigma_R, double sigma_az, Vec2& z, Mat2& Rm) {
    const double s = sind(az), c = cosd(az);
    z = {R * s, R * c};
    const double J[4] = {s, R * c, c, -R * s};
    const double D[2] = {sigma_R * sigma_R, std::pow(sigma_az * kDeg, 2)};
    for (int i = 0; i < 2; ++i) {
        for (int j = 0; j < 2; ++j) Rm[i * 2 + j] = J[i * 2] * D[0] * J[j * 2] + J[i * 2 + 1] * D[1] * J[j * 2 + 1];
    }
}

double azimuthSigma(double snr, double beamwidth, double km, double floor_deg) {
    return std::max(beamwidth / (km * std::sqrt(2 * snr)), floor_deg);
}

void immPredict(Track& trk, double t, const Vec2& q, const Mat2& Pt) {
    auto& im = trk.imm;
    const Vec2 mu = im.mu;
    Vec2 c{};
    for (int j = 0; j < 2; ++j) c[j] = Pt[0 * 2 + j] * mu[0] + Pt[1 * 2 + j] * mu[1];
    double W[2][2];   // W(i,j) = P(model i before | model j after)
    for (int i = 0; i < 2; ++i) {
        for (int j = 0; j < 2; ++j) W[i][j] = Pt[i * 2 + j] * mu[i] / c[j];
    }
    std::array<Vec4, 2> x0{};
    std::array<Mat4, 2> P0{};
    for (int j = 0; j < 2; ++j) {
        for (int k = 0; k < 4; ++k) x0[j][k] = im.x[0][k] * W[0][j] + im.x[1][k] * W[1][j];
    }
    for (int j = 0; j < 2; ++j) {
        for (int i = 0; i < 2; ++i) {
            Vec4 d;
            for (int k = 0; k < 4; ++k) d[k] = im.x[i][k] - x0[j][k];
            for (int a = 0; a < 4; ++a) {
                for (int b = 0; b < 4; ++b) P0[j][a * 4 + b] += W[i][j] * (im.P[i][a * 4 + b] + d[a] * d[b]);
            }
        }
    }
    for (int j = 0; j < 2; ++j) {
        kfPredict(x0[j], P0[j], t - trk.t, q[j]);
        im.x[j] = x0[j];
        im.P[j] = P0[j];
    }
    im.c = c;
    Vec4 x{};
    for (int j = 0; j < 2; ++j) {
        for (int k = 0; k < 4; ++k) x[k] += im.x[j][k] * c[j];
    }
    Mat4 P{};
    for (int j = 0; j < 2; ++j) {
        Vec4 d;
        for (int k = 0; k < 4; ++k) d[k] = im.x[j][k] - x[k];
        for (int a = 0; a < 4; ++a) {
            for (int b = 0; b < 4; ++b) P[a * 4 + b] += c[j] * (im.P[j][a * 4 + b] + d[a] * d[b]);
        }
    }
    trk.x = x;
    trk.P = P;
    trk.t = t;
}

void immUpdate(Track& trk, const Vec2& z, const Mat2& Rm) {
    auto& im = trk.imm;
    Vec2 L{};
    for (int j = 0; j < 2; ++j) {
        const Mat2 S = innovationCov(im.P[j], Rm);
        const double det = S[0] * S[3] - S[1] * S[2];
        L[j] = std::exp(-0.5 * gateDistance(im.x[j], im.P[j], z, Rm)) / (2 * kPi * std::sqrt(det));
        kfUpdate(im.x[j], im.P[j], z, Rm);
    }
    Vec2 mu = {L[0] * im.c[0], L[1] * im.c[1]};
    const double s = mu[0] + mu[1];
    if (!(s > 0) || !std::isfinite(mu[0]) || !std::isfinite(mu[1])) mu = im.c;   // keep the prior mix
    const double sm = mu[0] + mu[1];
    im.mu = {mu[0] / sm, mu[1] / sm};
    Vec4 x{};
    for (int j = 0; j < 2; ++j) {
        for (int k = 0; k < 4; ++k) x[k] += im.x[j][k] * im.mu[j];
    }
    Mat4 P{};
    for (int j = 0; j < 2; ++j) {
        Vec4 d;
        for (int k = 0; k < 4; ++k) d[k] = im.x[j][k] - x[k];
        for (int a = 0; a < 4; ++a) {
            for (int b = 0; b < 4; ++b) P[a * 4 + b] += im.mu[j] * (im.P[j][a * 4 + b] + d[a] * d[b]);
        }
    }
    trk.x = x;
    trk.P = P;
}

TrackManager::TrackManager(const TrackConfig& cfg, const HardwareConfig& hw, bool track_while_scan)
    : cfg_(cfg), beamwidth_(hw.beamwidth), km_(hw.km), tws_(track_while_scan) {
    imm_q_ = {cfg.q, cfg.imm_q_high};
    const double s0 = cfg.imm_switch[0], s1 = cfg.imm_switch[1];
    imm_Pt_ = {1 - s0, s0, s1, 1 - s1};
}

std::size_t TrackManager::index(int id) const {
    for (std::size_t k = 0; k < tracks_.size(); ++k) {
        if (tracks_[k].id == id) return k;
    }
    throw std::out_of_range("no active track " + std::to_string(id));
}

void TrackManager::measurement(const Detection& d, Vec2& z, Mat2& Rm) const {
    const double s_az = azimuthSigma(d.snr, beamwidth_, km_, cfg_.min_sigma_az);
    polarMeasurement(d.R, d.az, cfg_.sigma_R, s_az, z, Rm);
}

Track TrackManager::predictTrack(Track trk, double t) const {
    if (trk.has_imm) {
        immPredict(trk, t, imm_q_, imm_Pt_);
    } else {
        kfPredict(trk.x, trk.P, t - trk.t, cfg_.q);
        trk.t = t;
    }
    return trk;
}

Track TrackManager::correct(Track trk, double t, const Vec2& z, const Mat2& Rm) const {
    trk = predictTrack(trk, t);
    if (trk.has_imm) {
        immUpdate(trk, z, Rm);
    } else {
        kfUpdate(trk.x, trk.P, z, Rm);
    }
    trk.hits += 1;
    trk.misses = 0;
    return trk;
}

Track TrackManager::initiate(const Detection& d, const Vec2& z, const Mat2& Rm) {
    const double range_rate = -d.vel * (cfg_.doppler_init ? 1.0 : 0.0);
    Track trk;
    trk.id = next_id_++;
    trk.x = {z[0], range_rate * sind(d.az), z[1], range_rate * cosd(d.az)};
    trk.P.fill(0);
    trk.P[0 * 4 + 0] = Rm[0];
    trk.P[0 * 4 + 2] = Rm[1];
    trk.P[2 * 4 + 0] = Rm[2];
    trk.P[2 * 4 + 2] = Rm[3];
    trk.P[1 * 4 + 1] = cfg_.init_vel_sigma * cfg_.init_vel_sigma;
    trk.P[3 * 4 + 3] = cfg_.init_vel_sigma * cfg_.init_vel_sigma;
    trk.t = d.t;
    trk.hits = 1;
    trk.misses = 0;
    trk.confirmed = false;
    if (cfg_.filter == "imm") {
        const double p_man = 0.2;
        trk.has_imm = true;
        trk.imm.x = {trk.x, trk.x};
        trk.imm.P = {trk.P, trk.P};
        trk.imm.mu = {1 - p_man, p_man};
        trk.imm.c = trk.imm.mu;
    }
    return trk;
}

void TrackManager::searchUpdate(std::vector<Detection> dets, const std::vector<double>& beam_az) {
    std::vector<bool> used(tracks_.size(), false);
    std::stable_sort(dets.begin(), dets.end(), [](const Detection& a, const Detection& b) { return a.t < b.t; });
    for (const auto& d : dets) {
        Vec2 z;
        Mat2 Rm;
        measurement(d, z, Rm);
        bool skip = false;
        long best = -1;
        double best_d2 = cfg_.gate;
        bool best_conf = false;
        for (std::size_t k = 0; k < tracks_.size(); ++k) {
            const Track p = predictTrack(tracks_[k], d.t);
            const double d2 = gateDistance(p.x, p.P, z, Rm);
            if (d2 >= cfg_.gate) continue;
            const bool conf = tracks_[k].confirmed;
            if (conf && (!tws_ || used[k])) {
                skip = true;   // left to the track dwells (or already updated this scan)
            } else if (!used[k] && ((conf && !best_conf) || (conf == best_conf && d2 < best_d2))) {
                best = static_cast<long>(k);   // confirmed tracks first, then the nearest
                best_d2 = d2;
                best_conf = conf;
            }
        }
        if (best_conf) skip = false;
        if (skip) continue;
        if (best >= 0) {
            Track trk = correct(tracks_[best], d.t, z, Rm);
            if (!trk.confirmed && trk.hits >= cfg_.confirm_hits) {
                trk.confirmed = true;
                trk.t_confirmed = d.t;
            }
            tracks_[best] = trk;
            used[best] = true;
        } else {
            tracks_.push_back(initiate(d, z, Rm));
            used.push_back(true);
        }
    }
    const double half = beamwidth_ / 2;
    for (std::size_t k = 0; k < tracks_.size(); ++k) {
        if (used[k] || (tracks_[k].confirmed && !tws_)) continue;
        const double az = std::atan2(tracks_[k].x[0], tracks_[k].x[2]) / kDeg;
        for (double b : beam_az) {
            if (std::abs(az - b) <= half) {
                tracks_[k].misses += 1;
                break;
            }
        }
    }
}

void TrackManager::predict(int id, double t, Vec4& x, Mat4& P, double& R, double& az) const {
    const Track trk = predictTrack(tracks_[index(id)], t);
    x = trk.x;
    P = trk.P;
    R = std::hypot(x[0], x[2]);
    az = std::atan2(x[0], x[2]) / kDeg;
}

bool TrackManager::trackDwellUpdate(int id, const std::vector<Detection>& dets) {
    const std::size_t k = index(id);
    const Track trk = tracks_[k];
    long best = -1;
    double best_d2 = cfg_.gate;
    for (std::size_t j = 0; j < dets.size(); ++j) {
        Vec2 z;
        Mat2 Rm;
        measurement(dets[j], z, Rm);
        const Track p = predictTrack(trk, dets[j].t);
        const double d2 = gateDistance(p.x, p.P, z, Rm);
        if (d2 < best_d2) {
            best = static_cast<long>(j);
            best_d2 = d2;
        }
    }
    if (best < 0) {
        tracks_[k].misses += 1;
        return false;
    }
    Vec2 z;
    Mat2 Rm;
    measurement(dets[best], z, Rm);
    tracks_[k] = correct(trk, dets[best].t, z, Rm);
    return true;
}

void TrackManager::miss(int id) { tracks_[index(id)].misses += 1; }

void TrackManager::prune() {
    std::vector<Track> alive;
    for (auto& t : tracks_) {
        const bool gone = (t.confirmed && t.misses >= cfg_.max_miss_confirmed) ||
                          (!t.confirmed && t.misses >= cfg_.max_miss_tentative);
        if (gone) {
            dead_.push_back(t);
        } else {
            alive.push_back(t);
        }
    }
    tracks_ = std::move(alive);
    while (static_cast<int>(dead_.size()) > cfg_.keep_deleted) dead_.pop_front();
}

std::vector<int> TrackManager::confirmedIds(std::vector<double>* t_last) const {
    std::vector<int> ids;
    if (t_last) t_last->clear();
    for (const auto& t : tracks_) {
        if (!t.confirmed) continue;
        ids.push_back(t.id);
        if (t_last) t_last->push_back(t.t);
    }
    return ids;
}

}  // namespace radarsim
