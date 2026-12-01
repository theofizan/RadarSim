function trk = immUpdate(trk, z, Rm)
%IMMUPDATE Interacting multiple model update with a position measurement z = [x; y].
%   Each model is updated with its own Kalman gain; the mode probabilities are the predicted
%   ones (trk.imm.c, from immPredict) weighted by each model's measurement likelihood, and
%   trk.x / trk.P become the moment-matched combination.
%
%   Ref: [BarShalom01] sec. 11.6 (docs/references.md)
    n = size(trk.imm.x, 2);
    H = [1 0 0 0; 0 0 1 0];
    L = zeros(n, 1);
    for j = 1:n
        m = struct('x', trk.imm.x(:,j), 'P', trk.imm.P(:,:,j));
        nu = z - H*m.x;
        S = H * m.P * H' + Rm;
        L(j) = exp(-0.5 * (nu' / S * nu)) / (2*pi*sqrt(det(S)));
        m = tracker.kfUpdate(m, z, Rm);
        trk.imm.x(:,j) = m.x;
        trk.imm.P(:,:,j) = m.P;
    end
    mu = L .* trk.imm.c;
    if sum(mu) <= 0 || ~all(isfinite(mu))
        mu = trk.imm.c; % measurement far from every model: keep the prior mix
    end
    trk.imm.mu = mu / sum(mu);
    x = trk.imm.x * trk.imm.mu;
    P = zeros(4);
    for j = 1:n
        d = trk.imm.x(:,j) - x;
        P = P + trk.imm.mu(j) * (trk.imm.P(:,:,j) + d*d');
    end
    trk.x = x;
    trk.P = P;
end
