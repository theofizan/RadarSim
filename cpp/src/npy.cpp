#include "radarsim/npy.hpp"

#include <cstring>
#include <fstream>
#include <sstream>
#include <stdexcept>

namespace radarsim {

namespace {

std::size_t itemSize(const std::string& d) {
    const std::string t = d.substr(1);
    if (t == "f8" || t == "i8" || t == "c8") return 8;
    if (t == "f4" || t == "i4") return 4;
    if (t == "i2" || t == "u2") return 2;
    if (t == "u1" || t == "b1") return 1;
    if (t == "c16") return 16;
    throw std::runtime_error("npy: unsupported dtype " + d);
}

template <class T>
T readAs(const uint8_t* p) {
    T v;
    std::memcpy(&v, p, sizeof(T));
    return v;
}

double element(const std::string& d, const uint8_t* p) {
    const std::string t = d.substr(1);
    if (t == "f8") return readAs<double>(p);
    if (t == "f4") return readAs<float>(p);
    if (t == "i8") return static_cast<double>(readAs<int64_t>(p));
    if (t == "i4") return readAs<int32_t>(p);
    if (t == "i2") return readAs<int16_t>(p);
    if (t == "u2") return readAs<uint16_t>(p);
    if (t == "u1" || t == "b1") return *p;
    throw std::runtime_error("npy: not a real dtype " + d);
}

}  // namespace

std::size_t NpyArray::count() const {
    std::size_t n = 1;
    for (auto s : shape) n *= s;
    return n;
}

std::vector<double> NpyArray::asDouble() const {
    const std::size_t sz = itemSize(descr), n = count();
    std::vector<double> out(n);
    for (std::size_t i = 0; i < n; ++i) out[i] = element(descr, bytes.data() + i * sz);
    return out;
}

std::vector<std::complex<double>> NpyArray::asComplex() const {
    const std::size_t n = count();
    std::vector<std::complex<double>> out(n);
    if (descr == "<c16") {
        for (std::size_t i = 0; i < n; ++i) {
            out[i] = {readAs<double>(&bytes[16 * i]), readAs<double>(&bytes[16 * i + 8])};
        }
    } else if (descr == "<c8") {
        for (std::size_t i = 0; i < n; ++i) out[i] = {readAs<float>(&bytes[8 * i]), readAs<float>(&bytes[8 * i + 4])};
    } else {
        const auto r = asDouble();
        for (std::size_t i = 0; i < n; ++i) out[i] = r[i];
    }
    return out;
}

NpyArray loadNpy(const std::string& path) {
    std::ifstream f(path, std::ios::binary);
    if (!f) throw std::runtime_error("cannot open " + path);
    char magic[6];
    f.read(magic, 6);
    if (std::memcmp(magic, "\x93NUMPY", 6) != 0) throw std::runtime_error(path + " is not a .npy file");
    uint8_t ver[2];
    f.read(reinterpret_cast<char*>(ver), 2);
    uint32_t hlen = 0;
    if (ver[0] == 1) {
        uint16_t h16;
        f.read(reinterpret_cast<char*>(&h16), 2);
        hlen = h16;
    } else {
        f.read(reinterpret_cast<char*>(&hlen), 4);
    }
    std::string header(hlen, ' ');
    f.read(&header[0], hlen);

    NpyArray a;
    auto field = [&](const std::string& key) {
        const auto k = header.find("'" + key + "'");
        if (k == std::string::npos) throw std::runtime_error("npy header without " + key);
        return header.substr(header.find(':', k) + 1);
    };
    const std::string d = field("descr");
    const auto q1 = d.find('\'');
    a.descr = d.substr(q1 + 1, d.find('\'', q1 + 1) - q1 - 1);
    if (a.descr[0] == '>') throw std::runtime_error("npy: big endian not supported");
    if (field("fortran_order").find("True") < field("fortran_order").find(',')) {
        throw std::runtime_error("npy: Fortran order not supported");
    }
    const std::string s = field("shape");
    std::stringstream ss(s.substr(s.find('(') + 1, s.find(')') - s.find('(') - 1));
    std::string tok;
    while (std::getline(ss, tok, ',')) {
        if (tok.find_first_of("0123456789") != std::string::npos) a.shape.push_back(std::stoul(tok));
    }
    a.bytes.resize(a.count() * itemSize(a.descr));
    f.read(reinterpret_cast<char*>(a.bytes.data()), static_cast<std::streamsize>(a.bytes.size()));
    if (!f) throw std::runtime_error(path + ": truncated data");
    return a;
}

void saveNpy(const std::string& path, const std::string& descr, const std::vector<std::size_t>& shape,
             const void* data, std::size_t nbytes) {
    std::string sh;
    for (std::size_t i = 0; i < shape.size(); ++i) sh += std::to_string(shape[i]) + (shape.size() == 1 ? "," : (i + 1 < shape.size() ? ", " : ""));
    std::string header = "{'descr': '" + descr + "', 'fortran_order': False, 'shape': (" + sh + "), }";
    const std::size_t pad = (64 - (10 + header.size() + 1) % 64) % 64;
    header += std::string(pad, ' ') + "\n";
    std::ofstream f(path, std::ios::binary);
    if (!f) throw std::runtime_error("cannot write " + path);
    f.write("\x93NUMPY\x01\x00", 8);
    const auto hlen = static_cast<uint16_t>(header.size());
    f.write(reinterpret_cast<const char*>(&hlen), 2);
    f.write(header.data(), static_cast<std::streamsize>(header.size()));
    f.write(static_cast<const char*>(data), static_cast<std::streamsize>(nbytes));
}

Array2<Iq16> loadIq16(const std::string& path) {
    const NpyArray a = loadNpy(path);
    if (a.descr != "<i2" || a.shape.size() != 3 || a.shape[2] != 2) {
        throw std::runtime_error(path + ": expected int16 (pulses, samples, 2)");
    }
    Array2<Iq16> x(a.shape[0], a.shape[1]);
    std::memcpy(x.data.data(), a.bytes.data(), a.bytes.size());
    return x;
}

void saveIq16(const std::string& path, const Array2<Iq16>& x) {
    saveNpy(path, "<i2", {x.rows, x.cols, 2}, x.data.data(), x.size() * sizeof(Iq16));
}

void saveReal(const std::string& path, const Array2<real>& x, bool single) {
    if (single) {
        std::vector<float> v(x.data.begin(), x.data.end());
        saveNpy(path, "<f4", {x.rows, x.cols}, v.data(), v.size() * 4);
    } else {
        std::vector<double> v(x.data.begin(), x.data.end());
        saveNpy(path, "<f8", {x.rows, x.cols}, v.data(), v.size() * 8);
    }
}

}  // namespace radarsim
