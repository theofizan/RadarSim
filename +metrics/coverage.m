function cov = coverage(tracks, world, t_end, settle, radius, max_age)
%COVERAGE Fraction of time (%) each target is held by a confirmed track.
%   A target is covered at time t if a confirmed track update within radius (300 m) of it
%   was made in the previous max_age (1 s). Counted from settle (2 s) after the target
%   appears until t_end, while the target exists.
    if nargin < 4, settle = 2; end
    if nargin < 5, radius = 300; end
    if nargin < 6, max_age = 1; end
    n = numel(world.targets);
    tc = 0:0.25:t_end;
    covered = false(n, numel(tc));
    counted = false(n, numel(tc));
    for j = 1:n
        tg = world.targets(j);
        counted(j,:) = tc >= tg.t_on + settle & tc <= min(tg.t_off, t_end);
    end
    conf = tracks(arrayfun(@(t) any(t.hist(:,6)), tracks));
    for k = 1:numel(conf)
        h = conf(k).hist;
        h = h(h(:,6) == 1, :);
        for i = 1:size(h,1)
            tr = world.truth(h(i,1));
            near = find(vecnorm(h(i,[2 4])' - tr.pos, 2, 1) < radius & tr.alive);
            for j = near
                covered(j, tc >= h(i,1) & tc < h(i,1) + max_age) = true;
            end
        end
    end
    cov = 100 * sum(covered & counted, 2)' ./ max(sum(counted, 2)', 1);
end
