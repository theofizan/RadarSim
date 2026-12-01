// RadarSim C++ port: the front end interface (MATLAB frontend.HardwareTemplate, scene.Scene).
//
// The radar computer talks to the outside world only through these two calls, exactly as in
// MATLAB, so the simulator, a replay of recorded cubes and the real radio are interchangeable.
#pragma once

#include <map>
#include <string>
#include <vector>

#include "radarsim/types.hpp"
#include "radarsim/waveform.hpp"

namespace radarsim {

class FrontEnd {
public:
    virtual ~FrontEnd() = default;
    // Point the beam at dwell.az, tune to fc + dwell.freq_offset, transmit wf.M pulses of wf.tx
    // at wf.PRF and return wf.M x wf.num_samples complex samples per channel, sample 0 of each
    // pulse aligned with the start of that pulse's transmission (range bin 0).
    virtual IqCube transmitReceive(const DwellRequest& dwell, const Waveform& wf) = 0;
    // Same timing with the transmitter off (noise calibration).
    virtual IqCube noiseOnly(const DwellRequest& dwell, const Waveform& wf) = 0;
};

// Plays back recorded cubes in order (golden vectors or radio recordings in .npy).
class ReplayFrontEnd : public FrontEnd {
public:
    explicit ReplayFrontEnd(std::vector<IqCube> cubes) : cubes_(std::move(cubes)) {}
    IqCube transmitReceive(const DwellRequest& dwell, const Waveform& wf) override;
    IqCube noiseOnly(const DwellRequest& dwell, const Waveform& wf) override;
    std::size_t remaining() const { return cubes_.size() - next_; }

private:
    IqCube next(const DwellRequest& dwell);
    std::vector<IqCube> cubes_;
    std::size_t next_ = 0;
};

// Skeleton for the software defined radio (docs/cpp_port.md, section 7). Fill in with the
// radio's API (UHD for USRP, libiio for Pluto / AD936x, SoapySDR for others).
class SdrFrontEnd : public FrontEnd {
public:
    struct Settings {
        std::string device_args;     // e.g. "type=b200" or "ip:192.168.2.1"
        double fc = 5.8e9;
        double fs = 20e6;
        double rx_gain_dB = 30;      // set so thermal noise sits ~0.4 LSB rms (see the ICD)
        double tx_gain_dB = 0;
        std::string rotator_port;    // mechanical scan: azimuth positioner serial port
        double settle_s = 0.01;      // positioner settle time inside the dwell slot
    };
    explicit SdrFrontEnd(const Settings& s);
    ~SdrFrontEnd() override;
    IqCube transmitReceive(const DwellRequest& dwell, const Waveform& wf) override;
    IqCube noiseOnly(const DwellRequest& dwell, const Waveform& wf) override;

private:
    void loadWaveform(const Waveform& wf);   // once per mode: tx samples, PRF timing, rx gate
    void point(double az_deg);               // positioner command; returns once settled
    Settings s_;
    std::map<std::string, bool> loaded_;
};

}  // namespace radarsim
