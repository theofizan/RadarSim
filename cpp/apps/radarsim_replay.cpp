// radarsim_replay: run the signal processor on recorded dwells and time every block against
// the 10 Hz dwell clock (docs/cpp_port.md, section 6).
//
//   radarsim_replay <dir> [repeats]
//   <dir> holds radar.cfg, calibration.cfg and dwell<k>.cfg / dwell<k>_sum.npy / _del.npy,
//   as written by tools/export_golden.m (or by the radio's own recorder in the same layout).
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstdio>
#include <fstream>
#include <map>
#include <string>
#include <vector>

#include "radarsim/controller.hpp"
#include "radarsim/npy.hpp"

using namespace radarsim;
using Clock = std::chrono::steady_clock;

namespace {

double ms(Clock::time_point a, Clock::time_point b) {
    return std::chrono::duration<double, std::milli>(b - a).count();
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: %s <golden dir> [repeats]\n", argv[0]);
        return 2;
    }
    const std::string dir = argv[1];
    const int repeats = argc > 2 ? std::max(1, std::atoi(argv[2])) : 5;
    try {
        const RadarConfig cfg = RadarConfig::fromFile(dir + "/radar.cfg");
        RadarController ctrl(cfg);
        const auto cal = KeyValueFile::load(dir + "/calibration.cfg");
        for (const auto& kv : cfg.modes) {
            if (cal.has(kv.first)) ctrl.processor().setCalibration(kv.first, cal.num(kv.first));
        }

        std::vector<IqCube> cubes;
        for (int k = 1;; ++k) {
            const std::string base = dir + "/dwell" + std::to_string(k);
            if (!std::ifstream(base + ".cfg").good()) break;
            const auto m = KeyValueFile::load(base + ".cfg");
            IqCube c;
            c.sum = loadIq16(base + "_sum.npy");
            c.del = loadIq16(base + "_del.npy");
            c.dwell.id = static_cast<int>(m.num("id"));
            c.dwell.type = m.str("type");
            c.dwell.az = m.num("az");
            c.dwell.t0 = m.num("t0");
            c.dwell.mode = m.str("mode");
            c.dwell.duration = m.num("duration");
            cubes.push_back(std::move(c));
        }
        if (cubes.empty()) {
            std::fprintf(stderr, "no dwell<k>.cfg in %s\n", dir.c_str());
            return 1;
        }

        const double slot = cfg.sched.dwell_slot;
        std::printf("RadarSim C++ replay: %zu dwells, %s precision, dwell slot %.0f ms\n", cubes.size(),
                    sizeof(real) == 4 ? "single" : "double", slot * 1e3);
        std::map<std::string, double> t_block;
        double t_total = 0;
        int n = 0;
        for (int rep = 0; rep < repeats; ++rep) {
            for (const auto& c : cubes) {
                const ProcessorParams& prm = ctrl.processor().params(c.dwell.mode);
                const Fft fr(prm.Nfft), fd(prm.M);
                const auto t0 = Clock::now();
                Array2<cplx> s, d, Xs, Xd;
                toComplex(c.sum, s);
                toComplex(c.del, d);
                const auto t1 = Clock::now();
                pulseCompress(s, prm.H, fr);
                pulseCompress(d, prm.H, fr);
                const auto t2 = Clock::now();
                const auto ms_ = mtiFilter(s, prm.mti);
                const auto md_ = mtiFilter(d, prm.mti);
                const auto t3 = Clock::now();
                dopplerProcess(ms_, prm.M, fd, Xs);
                dopplerProcess(md_, prm.M, fd, Xd);
                const auto t4 = Clock::now();
                Array2<real> P(Xs.rows, Xs.cols);
                for (std::size_t i = 0; i < P.size(); ++i) P.data[i] = std::norm(Xs.data[i]);
                const auto cf = cfar2d(P, prm.cfar, prm.win, prm.alpha, prm.blind, prm.notch);
                const auto t5 = Clock::now();
                const auto r = ctrl.processor().process(c);   // the whole chain as the radar runs it
                const auto t6 = Clock::now();
                t_block["B3 int16 -> complex"] += ms(t0, t1);
                t_block["B4 pulse compression"] += ms(t1, t2);
                t_block["B5 clutter canceler"] += ms(t2, t3);
                t_block["B6 corner turn + Doppler FFT"] += ms(t3, t4);
                t_block["B7-B8 power map + CFAR"] += ms(t4, t5);
                t_total += ms(t5, t6);
                ++n;
                if (rep == 0) {
                    std::printf("\ndwell %d  az %+6.1f deg  t0 %.2f s: %zu CFAR peaks, %zu detections, noise rise %.2f dB\n",
                                c.dwell.id, c.dwell.az, c.dwell.t0, cf.ri.size(), r.dets.size(), r.noise_rise_dB);
                    for (const auto& x : r.dets) {
                        std::printf("   R %7.1f m  v %+6.2f m/s  az %+6.2f deg  SNR %6.1f dB\n", x.R, x.vel, x.az,
                                    10 * std::log10(x.snr));
                    }
                }
            }
        }
        std::printf("\nMean time per dwell over %d runs (both channels):\n", n);
        for (const auto& kv : t_block) std::printf("  %-32s %8.2f ms\n", kv.first.c_str(), kv.second / n);
        const double total = t_total / n;
        std::printf("  %-32s %8.2f ms  (%.0f%% of the %.0f ms slot)\n", "whole chain (process)", total,
                    slot > 0 ? 100 * total / (slot * 1e3) : 0.0, slot * 1e3);
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "error: %s\n", e.what());
        return 1;
    }
}
