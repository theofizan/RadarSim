function d2 = gateDistance(trk, z, Rm)
%GATEDISTANCE Squared Mahalanobis distance of measurement z from the (predicted) track.
%
%   Ref: [BarShalom01] sec. 5.4.2 (docs/references.md)
    H = [1 0 0 0; 0 0 1 0];
    nu = z - H*trk.x;
    S = H * trk.P * H' + Rm;
    d2 = nu' / S * nu;
end
