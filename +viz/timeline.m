function fig = timeline(res, t_window)
%TIMELINE Radar timeline: where the beam pointed and for what, over time.
%   viz.timeline(res)             res from runScenario
%   viz.timeline(res, [t0 t1])    a time window (s)
%   Top: beam azimuth of every dwell vs time, search in grey, track revisits in colour by
%   track, home-on-jam in magenta, with truth azimuths of the targets dashed. Bottom: the
%   share of radar time spent on search, track and home-on-jam dwells per second.
    L = res.dwell_log;
    if nargin < 2
        t_window = [0 res.sim_time];
    end
    fig = figure('Name', 'Timeline', 'Position', [80 80 1100 650]);
    tl = tiledlayout(fig, 3, 1, 'TileSpacing', 'compact');
    title(tl, sprintf('Radar Timeline: %s', res.name), 'Interpreter', 'none');

    ax = nexttile(tl, [2 1]);
    hold(ax, 'on');
    in = L.t0 >= t_window(1) & L.t0 <= t_window(2);
    s = in & L.type == "search";
    plot(ax, L.t0(s), L.az(s), '.', 'Color', [0.65 0.65 0.65], 'MarkerSize', 6, 'DisplayName', 'Search');
    k = in & L.type == "track";
    scatter(ax, L.t0(k), L.az(k), 10, mod(L.track_id(k), 7), 'filled', 'DisplayName', 'Track revisit');
    colormap(ax, lines(7));
    j = in & L.type == "hoj";
    if any(j)
        plot(ax, L.t0(j), L.az(j), 'm^', 'MarkerSize', 4, 'MarkerFaceColor', 'm', 'DisplayName', 'Home-on-jam');
    end
    tt = linspace(t_window(1), t_window(2), 200);
    first = true;
    for n = 1:numel(res.scn.targets)
        tg = res.scn.targets(n);
        [~, az] = util.xy2polar(scene.targetState(tg, tt));
        az(tt < tg.t_on | tt > tg.t_off) = NaN;
        h = plot(ax, tt, az, 'k--', 'LineWidth', 0.8, 'DisplayName', 'Target azimuth (truth)');
        if ~first
            h.HandleVisibility = 'off';
        end
        first = false;
    end
    grid(ax, 'on');
    xlim(ax, t_window);
    ylabel(ax, 'Beam Azimuth (deg)');
    legend(ax, 'Location', 'eastoutside');

    ax2 = nexttile(tl);
    edges = floor(t_window(1)):1:ceil(t_window(2));
    types = ["search" "track" "hoj"];
    occ = zeros(numel(edges)-1, 3);
    for i = 1:3
        sel = L.type == types(i) & L.t0 >= edges(1) & L.t0 < edges(end);
        occ(:,i) = accumarray(discretize(L.t0(sel), edges, 'IncludedEdge', 'left'), ...
            L.duration(sel), [numel(edges)-1 1], [], 0, false)' ./ diff(edges);
    end
    occ(isnan(occ)) = 0;
    b = bar(ax2, edges(1:end-1) + 0.5, 100*occ, 1, 'stacked', 'EdgeColor', 'none');
    b(1).FaceColor = [0.7 0.7 0.7];
    b(2).FaceColor = [0.85 0.33 0.1];
    b(3).FaceColor = [0.8 0 0.8];
    grid(ax2, 'on');
    xlim(ax2, t_window);
    ylim(ax2, [0 105]);
    xlabel(ax2, 'Time (s)');
    ylabel(ax2, 'Radar Time (%)');
    legend(ax2, {'Search', 'Track', 'Home-on-jam'}, 'Location', 'eastoutside');
end
