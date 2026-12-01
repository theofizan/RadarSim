// RadarSim C++ port: waveform design (MATLAB waveform.design, waveform.generate).
//
// Builds, for one waveform mode, the transmit pulse to load into the radio's exciter, the
// matched filter, and every size the processor needs. Pulse types ported: "LFM" and
// "phase" (P4, Barker13). A staggered mode uses PRF[0] here; WaveformManager in MATLAB
// cycles the others dwell to dwell (not yet ported).
#pragma once

#include <string>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/types.hpp"

namespace radarsim {

struct Waveform {
    std::string name;
    std::string type;
    std::string taper;           // resolved: "hamming" or "none"
    double tau = 0, B = 0, PRF = 0, PRI = 0;
    int M = 0;                   // pulses per dwell = Doppler bins
    int num_samples = 0;         // range samples recorded per pulse (receive gate)
    int num_tx = 0;              // samples in the transmitted pulse
    int Nfft = 0;                // fast convolution FFT length
    int cfar_step = 1;           // range spacing of ~independent noise after the matched filter
    double duration = 0;         // CPI (s)
    double fs = 0, dR = 0, lambda = 0;
    double R_amb = 0, R_max = 0, R_blind = 0;
    double v_unamb = 0, v_res = 0;
    double psl = 0;              // worst peak range sidelobe (power) over fractional delays
    double pc_gain = 0;          // matched filter SNR gain
    std::vector<double> vel;     // closing velocity of each Doppler bin (m/s), fftshifted
    std::vector<std::complex<double>> tx;    // transmitted samples (num_tx)
    std::vector<std::complex<double>> ref;   // matched filter reference (tapered for LFM)
    std::vector<cplx> H;                     // conj(FFT(ref, Nfft))
};

// Analytic pulse of mode m at times t (s, 0 = pulse start); unit amplitude, zero outside.
std::vector<std::complex<double>> generatePulse(const ModeConfig& m, const std::vector<double>& t);

Waveform design(const ModeConfig& m, const HardwareConfig& hw);

// Peak range sidelobe (power, relative to the peak) of tx through the matched filter ref.
double peakSidelobe(const std::vector<std::complex<double>>& tx, const std::vector<std::complex<double>>& ref);

std::vector<double> hammingWindow(int n);   // column of MATLAB util.hammingWindow

}  // namespace radarsim
