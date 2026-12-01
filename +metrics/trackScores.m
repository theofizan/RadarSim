function [T, err] = trackScores(tracks, world, false_dist)
%TRACKSCORES Score every track that was ever confirmed against the truth.
%   [T, err] = metrics.trackScores(tracks, world, false_dist)
%   Each confirmed update is matched to the nearest live target; the track's target is the
%   one it matched most often. T has one row per track:
%     Track, Target, Updates, RMS_pos_err_m, RMS_vel_err_m_s (second half of the track),
%     Confirmed_at_s, False (RMS position error > false_dist, default 500 m)
%   err{k} = [t, position error] for plotting.
    if nargin < 3
        false_dist = 500;
    end
    conf = tracks(arrayfun(@(t) any(t.hist(:,6)), tracks));
    names = {world.targets.name};
    n = numel(conf);
    [id, nup, rms_pos, rms_vel, t_conf] = deal(zeros(n, 1));
    tgt = cell(n, 1);
    err = cell(1, n);
    for k = 1:n
        h = conf(k).hist;
        h = h(h(:,6) == 1, :);
        e = zeros(size(h,1), 1);
        match = zeros(size(h,1), 1);
        ve = zeros(size(h,1), 1);
        for i = 1:size(h,1)
            tr = world.truth(h(i,1));
            d = vecnorm(h(i,[2 4])' - tr.pos, 2, 1);
            d(~tr.alive) = Inf;
            [e(i), match(i)] = min(d);
            ve(i) = norm(h(i,[3 5])' - tr.vel(:,match(i)));
        end
        id(k) = conf(k).id;
        nup(k) = size(h,1);
        tgt{k} = names{mode(match)};
        rms_pos(k) = sqrt(mean(e.^2));
        rms_vel(k) = sqrt(mean(ve(ceil(end/2):end).^2));
        t_conf(k) = h(1,1);
        err{k} = [h(:,1) e];
    end
    is_false = rms_pos > false_dist;
    T = table(id, tgt, nup, rms_pos, rms_vel, t_conf, is_false, 'VariableNames', ...
        {'Track', 'Target', 'Updates', 'RMS_pos_err_m', 'RMS_vel_err_m_s', 'Confirmed_at_s', 'False'});
end
