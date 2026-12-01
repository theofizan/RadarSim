// RadarSim C++ port: data types shared by every block (docs/cpp_port.md, section 3).
//
// Conventions
//   * Arrays are row-major. An IQ cube is pulses x range samples (one pulse contiguous, the
//     order samples arrive from the radio); a range-Doppler map is range x Doppler.
//   * Indices are 0-based (MATLAB's are 1-based: rbin_cpp = rbin_matlab - 1).
//   * Doppler bins are fftshifted: bin M/2 is zero Doppler, matching wf.vel in MATLAB.
//   * Coordinates: radar at the origin, x east, y north (boresight); azimuth in degrees from
//     +y toward +x; closing velocity positive inbound. Times in seconds of radar time.
#pragma once

#include <array>
#include <complex>
#include <cstddef>
#include <cstdint>
#include <limits>
#include <string>
#include <vector>

namespace radarsim {

// Signal processing precision. double reproduces MATLAB to ~1e-12; build with
// -DRADARSIM_SINGLE=ON for float on an embedded target (tests then use looser tolerances).
#ifdef RADARSIM_SINGLE
using real = float;
#else
using real = double;
#endif
using cplx = std::complex<real>;

constexpr double kPi = 3.14159265358979323846;
constexpr double kInf = std::numeric_limits<double>::infinity();
constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();

// Row-major 2-D array: element (i, j) at data[i * cols + j].
template <class T>
struct Array2 {
    std::size_t rows = 0;
    std::size_t cols = 0;
    std::vector<T> data;

    Array2() = default;
    Array2(std::size_t r, std::size_t c, const T& v = T{}) : rows(r), cols(c), data(r * c, v) {}
    void resize(std::size_t r, std::size_t c, const T& v = T{}) {
        rows = r;
        cols = c;
        data.assign(r * c, v);
    }
    T& operator()(std::size_t i, std::size_t j) { return data[i * cols + j]; }
    const T& operator()(std::size_t i, std::size_t j) const { return data[i * cols + j]; }
    T* row(std::size_t i) { return data.data() + i * cols; }
    const T* row(std::size_t i) const { return data.data() + i * cols; }
    std::size_t size() const { return data.size(); }
};

// One complex ADC sample as the radio delivers it (12-bit codes in 16-bit words).
struct Iq16 {
    int16_t i = 0;
    int16_t q = 0;
};

// Dwell request from the scheduler (MATLAB: scheduler.Scheduler.makeDwell).
struct DwellRequest {
    int id = 0;
    std::string type;       // "search", "track", "hoj" or "cal"
    double az = 0;          // beam azimuth (deg)
    double t0 = 0;          // time of the first pulse (s)
    std::string mode;       // waveform mode name
    double freq_offset = 0; // carrier offset (Hz), frequency agility
    int track_id = -1;      // track being revisited, -1 for none (MATLAB NaN)
    double duration = 0;    // time the dwell occupies (s): max(CPI, sched.dwell_slot)
};

// Front end output for one dwell: sum and difference (monopulse) channels.
struct IqCube {
    DwellRequest dwell;
    Array2<Iq16> sum;   // pulses x range samples
    Array2<Iq16> del;   // pulses x range samples
};

// One detection (MATLAB: sigproc.emptyDetections).
struct Detection {
    double R = 0;        // range (m), interpolated between bins
    double vel = 0;      // closing velocity (m/s)
    double snr = 0;      // cell power over the CFAR noise estimate
    double az = 0;       // monopulse azimuth (deg)
    double t = 0;        // dwell center time (s)
    int rbin = 0;        // range bin (0-based)
    int dbin = 0;        // Doppler bin (0-based, fftshifted)
    double beam_az = 0;  // beam pointing azimuth (deg)
    int dwell_id = 0;
};

using Vec2 = std::array<double, 2>;
using Vec4 = std::array<double, 4>;
using Mat2 = std::array<double, 4>;   // row-major 2 x 2
using Mat4 = std::array<double, 16>;  // row-major 4 x 4

// Interacting multiple model state (two constant velocity models).
struct ImmState {
    std::array<Vec4, 2> x{};
    std::array<Mat4, 2> P{};
    Vec2 mu{};  // mode probabilities after the last update
    Vec2 c{};   // predicted mode probabilities (set by immPredict, used by immUpdate)
};

// Track (MATLAB: tracker.TrackManager track struct). State x = [x vx y vy].
struct Track {
    int id = 0;
    Vec4 x{};
    Mat4 P{};
    double t = 0;
    int hits = 0;
    int misses = 0;
    bool confirmed = false;
    double t_confirmed = kNaN;
    bool has_imm = false;
    ImmState imm;
};

}  // namespace radarsim
