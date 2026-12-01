function trk = kfPredict(trk, t, q)
%KFPREDICT Constant velocity Kalman prediction of track state [x vx y vy] to time t.
%   q is the white acceleration noise density (m/s^2), the same in x and y.
%
%   Ref: [BarShalom01] sec. 6.3.2 (docs/references.md)
    dt = t - trk.t;
    F1 = [1 dt; 0 1];
    Q1 = q^2 * [dt^3/3 dt^2/2; dt^2/2 dt];
    F = blkdiag(F1, F1);
    Q = blkdiag(Q1, Q1);
    trk.x = F * trk.x;
    trk.P = F * trk.P * F' + Q;
    trk.t = t;
end
