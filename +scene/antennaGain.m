function g = antennaGain(off, hw)
%ANTENNAGAIN One-way power pattern relative to the peak at azimuth offset off (deg).
%   Gaussian mainlobe with a flat sidelobe floor. One-way power = two-way voltage.
%
%   Ref: [Sherman11] (docs/references.md)
    g = max(exp(-4*log(2)*(off/hw.beamwidth).^2), hw.sidelobe);
end
