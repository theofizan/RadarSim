function trk = immPredict(trk, t, q, Pt)
%IMMPREDICT Interacting multiple model prediction to time t (constant velocity models).
%   trk = tracker.immPredict(trk, t, q, Pt)
%     q    process noise of each model (m/s^2), e.g. [3 40]: a quiet and a maneuvering model
%     Pt   mode transition matrix, Pt(i,j) = P(model j next | model i now)
%   trk.imm holds the per-model states x (4 x n), covariances P (4 x 4 x n) and mode
%   probabilities mu (n x 1). The step mixes the model states, predicts each with its own q,
%   and sets trk.x / trk.P to the moment-matched combination (used for gating and pointing)
%   and trk.imm.c to the predicted mode probabilities (used by immUpdate).
%
%   Ref: [BarShalom01] sec. 11.6 (docs/references.md)
    n = numel(q);
    mu = trk.imm.mu(:);
    c = Pt' * mu;                       % predicted mode probabilities
    W = (Pt .* mu) ./ c';               % W(i,j) = P(model i before | model j after)
    x0 = trk.imm.x * W;                 % mixed initial states (4 x n)
    P0 = zeros(4, 4, n);
    for j = 1:n
        for i = 1:n
            d = trk.imm.x(:,i) - x0(:,j);
            P0(:,:,j) = P0(:,:,j) + W(i,j) * (trk.imm.P(:,:,i) + d*d');
        end
    end
    for j = 1:n
        m = struct('x', x0(:,j), 'P', P0(:,:,j), 't', trk.t);
        m = tracker.kfPredict(m, t, q(j));
        trk.imm.x(:,j) = m.x;
        trk.imm.P(:,:,j) = m.P;
    end
    trk.imm.c = c;
    [trk.x, trk.P] = combine(trk.imm.x, trk.imm.P, c);
    trk.t = t;
end

function [x, P] = combine(X, PP, w)
    x = X * w;
    P = zeros(4);
    for j = 1:numel(w)
        d = X(:,j) - x;
        P = P + w(j) * (PP(:,:,j) + d*d');
    end
end
