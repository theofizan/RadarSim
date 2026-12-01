// RadarSim C++ port: signal processor, IQ cube -> detections (MATLAB sigproc.*).
//
// Chain per dwell (docs/cpp_port.md, blocks B3-B8):
//   int16 IQ -> complex -> pulse compression (fast convolution, Nfft) -> MTI -> corner turn ->
//   Hamming Doppler FFT (fftshifted) -> |.|^2 -> 2-D CFAR -> local peaks -> sidelobe blanking ->
//   parabolic range interpolation, monopulse azimuth, SNR -> detections
// plus the map median (noise floor rise against calibration) and the whole-map monopulse
// bearing (jam strobe). Not ported: the sidelobe canceler (needs the auxiliary channel).
#pragma once

#include <map>
#include <string>
#include <vector>

#include "radarsim/cfar.hpp"
#include "radarsim/config.hpp"
#include "radarsim/fft.hpp"
#include "radarsim/types.hpp"
#include "radarsim/waveform.hpp"

namespace radarsim {

// Per-mode constants of the chain, built once (MATLAB SignalProcessor.params).
struct ProcessorParams {
    std::string mode;
    int M = 0;            // Doppler bins (pulses)
    int N = 0;            // range samples
    int Nfft = 0;
    std::vector<cplx> H;  // matched filter, conj(FFT(ref, Nfft))
    std::string mti;
    CfarConfig cfar;
    CfarWindow win;
    double alpha = 0;
    int num_tx = 0;
    int blind = 0;        // range bins not tested at the start (num_tx when blanking)
    std::vector<uint8_t> notch;   // per Doppler bin
    double psl = 0, psl_dop = 0, margin = 0;
};

ProcessorParams makeParams(const Waveform& wf, const ProcConfig& proc, const HardwareConfig& hw);

// Block functions, exposed for unit tests and for profiling on the target.
void toComplex(const Array2<Iq16>& in, Array2<cplx>& out);                       // B2
void pulseCompress(Array2<cplx>& x, const std::vector<cplx>& H, const Fft& fft);  // B3, in place
Array2<cplx> mtiFilter(const Array2<cplx>& y, const std::string& mti);            // B4
void dopplerProcess(const Array2<cplx>& y, int M, const Fft& fft, Array2<cplx>& X);  // B5: corner turn + window + FFT
std::vector<int> blankSidelobes(const std::vector<int>& ri, const std::vector<int>& di, const Array2<real>& P,
                                double psl_range, double psl_doppler, int range_extent, double margin);  // B7
double median(std::vector<real> v);

struct DwellResult {
    DwellRequest dwell;
    std::vector<Detection> dets;
    Array2<real> P;             // range x Doppler power
    double median = 0;          // median map power
    double noise_rise_dB = 0;   // median over the calibrated noise floor (0 if not calibrated)
    double strobe_ratio = 0;    // power-weighted monopulse ratio of the whole map
    double strobe_az = 0;       // its bearing (deg)
    int num_cfar = 0;           // CFAR peaks before sidelobe blanking
};

class SignalProcessor {
public:
    SignalProcessor(const RadarConfig& cfg, const std::map<std::string, Waveform>& modes);

    void calibrate(const IqCube& noise_only);               // reference floor for its mode
    void setCalibration(const std::string& mode, double median_power);
    DwellResult process(const IqCube& cube) const;
    const ProcessorParams& params(const std::string& mode) const;
    const Waveform& waveform(const std::string& mode) const;

private:
    struct ModeData {
        Waveform wf;
        ProcessorParams prm;
        Fft fft_range;     // Nfft
        Fft fft_doppler;   // M
        double cal = 0;
    };
    void rangeDoppler(const Array2<Iq16>& x, const ModeData& md, Array2<cplx>& X) const;

    HardwareConfig hw_;
    std::map<std::string, ModeData> modes_;
};

// Same target in neighboring beams: keep only the strongest report (MATLAB sigproc.mergeBeams).
std::vector<Detection> mergeBeams(const std::vector<Detection>& dets, const MergeConfig& merge, double dR,
                                  double beamwidth);

}  // namespace radarsim
