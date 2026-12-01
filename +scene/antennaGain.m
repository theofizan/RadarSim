function g = antennaGain(off, hw)
%ANTENNAGAIN One-way power gain at azimuth offset off (deg) from the beam, for any antenna.
%   Kept for convenience; antenna.pattern gives the sum and difference voltages.
%
%   Ref: [Sherman11] (docs/references.md)
    g = abs(antenna.pattern(hw.ant, off, 0)).^2;
end
