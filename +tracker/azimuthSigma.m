function s = azimuthSigma(snr, beamwidth, km, floor_deg)
%AZIMUTHSIGMA Monopulse angle accuracy (deg): beamwidth / (km sqrt(2 SNR)), floored.
%
%   Ref: [Sherman11] (docs/references.md)
    s = max(beamwidth ./ (km * sqrt(2*snr)), floor_deg);
end
