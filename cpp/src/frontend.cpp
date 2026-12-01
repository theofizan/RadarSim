#include "radarsim/frontend.hpp"

#include <stdexcept>

namespace radarsim {

IqCube ReplayFrontEnd::next(const DwellRequest& dwell) {
    if (next_ >= cubes_.size()) throw std::out_of_range("replay: no more recorded cubes");
    IqCube c = cubes_[next_++];
    c.dwell = dwell;
    return c;
}

IqCube ReplayFrontEnd::transmitReceive(const DwellRequest& dwell, const Waveform&) { return next(dwell); }
IqCube ReplayFrontEnd::noiseOnly(const DwellRequest& dwell, const Waveform&) { return next(dwell); }

// ---- SDR skeleton: every step the radio driver has to provide, in order --------------------

SdrFrontEnd::SdrFrontEnd(const Settings& s) : s_(s) {
    // 1. open the device (s_.device_args), set both receive channels coherent (shared LO),
    //    sample rate s_.fs, analog bandwidth >= waveform B, LO s_.fc, fixed gains (no AGC:
    //    the CFAR and the noise calibration assume a constant gain), DC offset / IQ
    //    correction off or frozen after calibration.
    // 2. open the positioner (s_.rotator_port) for mechanical scan.
    throw std::logic_error("SdrFrontEnd: not implemented for this radio yet (docs/cpp_port.md)");
}

SdrFrontEnd::~SdrFrontEnd() = default;

void SdrFrontEnd::loadWaveform(const Waveform& wf) {
    // Load wf.tx (num_tx samples, scaled to the DAC range) as a pulse train with period
    // round(wf.PRI * fs) samples, and a receive gate of wf.num_samples samples starting at each
    // pulse's first transmitted sample. FPGA timed commands or a TX/RX burst of the whole CPI
    // (wf.M pulses) both work; the receive buffer must hold wf.M x wf.num_samples x 2 channels.
    loaded_[wf.name] = true;
}

void SdrFrontEnd::point(double) {
    // Command the azimuth positioner and wait until it reports settled (or s_.settle_s).
}

IqCube SdrFrontEnd::transmitReceive(const DwellRequest& dwell, const Waveform& wf) {
    if (!loaded_.count(wf.name)) loadWaveform(wf);
    point(dwell.az);
    // retune if dwell.freq_offset != 0, arm TX and RX on the same timestamp, collect one CPI,
    // copy into IqCube.sum / .del (pulses x samples, int16 I/Q), set cube.dwell = dwell.
    throw std::logic_error("SdrFrontEnd::transmitReceive not implemented");
}

IqCube SdrFrontEnd::noiseOnly(const DwellRequest& dwell, const Waveform& wf) {
    // as transmitReceive with the transmitter muted (TX gain to minimum or PA disabled)
    (void)dwell;
    (void)wf;
    throw std::logic_error("SdrFrontEnd::noiseOnly not implemented");
}

}  // namespace radarsim
