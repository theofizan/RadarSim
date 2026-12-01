// RadarSim C++ port: configuration (docs/cpp_port.md, section 4).
//
// The radar reads the flat "key value" file that MATLAB's config.toText writes, with the same
// dotted names as config.defaults (radar.fs, proc.cfar.type, waveform.modes.search.tau ...).
// KeyValueFile is the raw reader; RadarConfig is the typed view the blocks use.
#pragma once

#include <array>
#include <map>
#include <string>
#include <vector>

namespace radarsim {

class KeyValueFile {
public:
    static KeyValueFile load(const std::string& path);   // throws std::runtime_error
    static KeyValueFile parse(const std::string& text);

    bool has(const std::string& key) const;
    bool isEmpty(const std::string& key) const;           // present with no value ([] in MATLAB)
    std::string str(const std::string& key) const;
    double num(const std::string& key) const;
    double num(const std::string& key, double fallback) const;
    std::vector<double> vec(const std::string& key) const;
    std::vector<std::string> keysWithPrefix(const std::string& prefix) const;

private:
    std::map<std::string, std::string> values_;
};

// waveform.mode
struct ModeConfig {
    std::string name;
    std::string type = "LFM";        // "LFM" or "phase" (LFM+phase, stepped LFM not ported)
    double tau = 20e-6;
    double B = 5e6;
    std::vector<double> PRF{5e3};    // more than one = staggered (cycled dwell to dwell)
    int pulses = 32;
    std::string phase_code = "P4";   // "P4" or "Barker13"
    int num_chips = 16;
    std::string taper = "auto";      // "auto", "hamming" or "none"
    double rx_window = 0;            // receive range gate (s), 0 = whole PRI
};

struct CfarConfig {
    std::string type = "CA";         // "CA", "GOCA", "SOCA", "OS"
    double pfa = 1e-6;
    std::array<int, 2> guard{2, 1};  // [range Doppler] each side
    std::array<int, 2> ref{8, 2};
    double os_rank = 0.75;
};

struct MergeConfig {
    double range_bins = 2;
    double vel = 10;
    double beamwidths = 1.5;
};

struct ProcConfig {
    std::string mti = "none";        // "none", "2pulse", "3pulse", "mean"
    double notch_v = 0;
    CfarConfig cfar;
    double doppler_sidelobe_dB = -40;
    double blank_margin_dB = 6;
    MergeConfig merge;
};

struct SchedConfig {
    std::array<double, 2> search_sector{-45, 45};
    double beam_spacing = 0;         // 0 = one beamwidth
    int beams_per_segment = 8;
    double dwell_slot = 0;           // fixed dwell clock (s), 0 = back to back
    double max_track_az = 60;
    int max_track_dwells = 1 << 30;
    std::string revisit = "frame";   // "frame", "adaptive", "none" (track while scan)
    double revisit_sigma = 0.3;
    double max_revisit_interval = 1;
};

struct TrackConfig {
    std::string filter = "cv";       // "cv" or "imm"
    double q = 3;
    double imm_q_high = 40;
    std::array<double, 2> imm_switch{0.01, 0.1};
    double sigma_R = 10;
    double min_sigma_az = 0.02;
    double gate = 13.8;
    int confirm_hits = 3;
    int max_miss_tentative = 2;
    int max_miss_confirmed = 3;
    int keep_deleted = 100;          // MATLAB Inf -> capped here
    bool doppler_init = true;
    double init_vel_sigma = 50;
};

// Derived hardware (MATLAB config.derive), written by config.toText(p, file, hw).
struct HardwareConfig {
    double c = 299792458;
    double fc = 0;
    double lambda = 0;
    double fs = 0;
    double dR = 0;                   // range per sample (m)
    double beamwidth = 0;            // boresight 3 dB beamwidth (deg)
    double km = 0;                   // boresight monopulse slope
    bool blanking = true;
    std::vector<std::array<double, 3>> ant_cal;   // rows [scan bw km]

    // beamwidth and monopulse slope at a scan angle (linear, extrapolated)
    void calAt(double scan_deg, double& bw, double& km_out) const;
};

struct RadarConfig {
    HardwareConfig hw;
    std::map<std::string, ModeConfig> modes;
    std::map<std::string, std::string> assign;   // dwell type -> mode name
    ProcConfig proc;
    SchedConfig sched;
    TrackConfig track;

    static RadarConfig fromFile(const std::string& path);
    static RadarConfig fromKeyValues(const KeyValueFile& kv);
};

}  // namespace radarsim
