// RadarSim C++ port: NumPy .npy files (version 1.0, little endian, C order).
//
// The golden test vectors (tools/export_golden.m) and the radio's own recordings use this
// format, so a recorded cube can be replayed in MATLAB (util.readNpy -> frontend.Replay).
#pragma once

#include <complex>
#include <cstdint>
#include <string>
#include <vector>

#include "radarsim/types.hpp"

namespace radarsim {

struct NpyArray {
    std::string descr;                // e.g. "<f8", "<i2", "<c16"
    std::vector<std::size_t> shape;
    std::vector<uint8_t> bytes;       // raw little endian payload

    std::size_t count() const;        // number of elements
    std::vector<double> asDouble() const;                     // real types
    std::vector<std::complex<double>> asComplex() const;      // complex (or real) types
};

NpyArray loadNpy(const std::string& path);
void saveNpy(const std::string& path, const std::string& descr, const std::vector<std::size_t>& shape,
             const void* data, std::size_t nbytes);

// IQ cube channel: int16 array of shape (pulses, samples, 2)
Array2<Iq16> loadIq16(const std::string& path);
void saveIq16(const std::string& path, const Array2<Iq16>& x);
// real 2-D array as float32 / float64
void saveReal(const std::string& path, const Array2<real>& x, bool single = true);

}  // namespace radarsim
