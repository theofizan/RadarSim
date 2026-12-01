// RadarSim C++ port: 2-D CFAR (MATLAB sigproc.cfarWindow, cfarAlpha, cfar2d).
#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include "radarsim/config.hpp"
#include "radarsim/types.hpp"

namespace radarsim {

// Reference window: (2L+1) x (2w+1) mask over [range offset, Doppler offset], 1 = reference
// cell. Reference range rows are spaced by step bins; guard cells and the cell under test
// are 0.
struct CfarWindow {
    int L = 0;   // range half size
    int w = 0;   // Doppler half size
    Array2<uint8_t> mask;
    struct Offset {
        int dr, dd;
    };
    std::vector<Offset> all;      // every reference cell
    std::vector<Offset> before;   // range offset < 0 (one half, GO/SO)
    std::vector<Offset> after;    // range offset > 0 (the other half)
    int count() const { return static_cast<int>(all.size()); }
};

CfarWindow cfarWindow(const CfarConfig& cfar, int step);

// Threshold multiplier for the design Pfa (square law noise), as MATLAB sigproc.cfarAlpha:
// closed form for CA, bisection for GO/SO (effective independent cells after the Doppler
// window) and OS.
double cfarAlpha(const CfarConfig& cfar, int step, int M, const std::string& mti);

struct CfarResult {
    std::vector<int> ri;   // range bin of each local peak over threshold (0-based)
    std::vector<int> di;   // Doppler bin
    Array2<real> noise;    // noise estimate per cell, +Inf where nothing is tested
};

// P: range x Doppler power. blind: range bins blanked while transmitting (cells whose
// window reaches into them or past the far edge are not tested). notch: per Doppler bin,
// nonzero = no detections. Circular in Doppler. Detections are in MATLAB find() order
// (Doppler bin major, then range), local peaks of the 3 x 3 neighborhood only.
CfarResult cfar2d(const Array2<real>& P, const CfarConfig& cfar, const CfarWindow& win, double alpha,
                  int blind, const std::vector<uint8_t>& notch);

}  // namespace radarsim
