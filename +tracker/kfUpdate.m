function trk = kfUpdate(trk, z, Rm)
%KFUPDATE Kalman update of track state [x vx y vy] with a position measurement z = [x; y].
%   Joseph form for the covariance, so it stays symmetric and positive definite.
%
%   Ref: [BarShalom01] sec. 5.2 (docs/references.md)
    H = [1 0 0 0; 0 0 1 0];
    S = H * trk.P * H' + Rm;
    K = trk.P * H' / S;
    trk.x = trk.x + K * (z - H*trk.x);
    I_KH = eye(4) - K*H;
    trk.P = I_KH * trk.P * I_KH' + K * Rm * K';
end
