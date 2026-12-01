function ppi(ax, world, tracks, det_log, t, search_az, R_max, scan, hoj_az)
%PPI Plan position display: truth, search detections, tracks, jam strobes.
%   viz.ppi(ax, world, tracks, det_log, t, search_az, R_max, scan, hoj_az)
%     world      scene.Scene (truth trajectories)
%     tracks     track structs to draw (confirmed: red line with a 10 s velocity leader,
%                tentative: green dots)
%     det_log    [t x y] search detections after beam merging
%     search_az  search beam azimuths (deg), R_max instrumented range (m)
%     scan       last full scan of strobes [t az rise_dB strobe_az]; beams whose noise floor
%                is well above the rest are drawn as jam strobes
%     hoj_az     home-on-jam bearing (deg), NaN if none
    if nargin < 8, scan = zeros(0, 4); end
    if nargin < 9, hoj_az = NaN; end
    cla(ax);
    hold(ax, 'on');
    Rk = R_max / 1e3;

    a = linspace(search_az(1), search_az(end), 100);
    plot(ax, [0 Rk*sind(a) 0], [0 Rk*cosd(a) 0], 'Color', [0.7 0.7 0.7], 'HandleVisibility', 'off');
    for r = 5:5:Rk
        plot(ax, r*sind(a), r*cosd(a), ':', 'Color', [0.85 0.85 0.85], 'HandleVisibility', 'off');
    end

    h = gobjects(0);
    names = {};
    if ~isempty(scan)
        floor_dB = median(scan(:,3));
        first = true;
        for k = 1:size(scan, 1)
            rise = scan(k,3) - max(floor_dB, 0);
            if scan(k,3) > 3 && rise > 6
                hs = plot(ax, [0 Rk*sind(scan(k,2))], [0 Rk*cosd(scan(k,2))], 'Color', [1 0 1], ...
                    'LineWidth', 0.5 + min(rise, 40)/8);
                if first
                    h(end+1) = hs; names{end+1} = 'Jam Strobes'; %#ok<AGROW>
                    first = false;
                end
            end
        end
    end
    if isfinite(hoj_az)
        h(end+1) = plot(ax, [0 Rk*sind(hoj_az)], [0 Rk*cosd(hoj_az)], '--', 'Color', [0.6 0 0.6], 'LineWidth', 1.5);
        names{end+1} = 'Home-on-Jam Bearing';
    end

    if ~isempty(det_log)
        h(end+1) = plot(ax, det_log(:,2)/1e3, det_log(:,3)/1e3, '.', 'Color', [0.3 0.5 0.9], 'MarkerSize', 5);
        names{end+1} = 'Search Detections';
    end

    hT = [];
    for k = 1:numel(world.targets)
        tg = world.targets(k);
        t0 = min(tg.t_on, t);
        t1 = min(tg.t_off, t);
        if t < tg.t_on
            continue
        end
        tt = linspace(t0, t1, 60);
        p = scene.targetState(tg, tt);
        hT = plot(ax, p(1,:)/1e3, p(2,:)/1e3, 'k--');
        plot(ax, p(1,end)/1e3, p(2,end)/1e3, 'k^', 'MarkerFaceColor', 'k', 'HandleVisibility', 'off');
        text(ax, p(1,end)/1e3 + 0.025*Rk, p(2,end)/1e3, tg.name, 'FontSize', 8);
    end
    if ~isempty(hT)
        h(end+1) = hT; names{end+1} = 'Truth';
    end
    for k = 1:numel(world.jammers)
        if strcmp(world.jammers(k).type, 'SOJ')
            pj = world.jammerPosition(k, t);
            if pj(2) <= Rk*1e3 && abs(pj(1)) <= 0.75*Rk*1e3
                plot(ax, pj(1)/1e3, pj(2)/1e3, 'mp', 'MarkerSize', 12, 'MarkerFaceColor', 'm', 'HandleVisibility', 'off');
            end
        end
    end

    hC = [];
    hN = [];
    for k = 1:numel(tracks)
        hh = tracks(k).hist;
        if any(hh(:,6))
            hh = hh(hh(:,6) == 1, :);
            hC = plot(ax, hh(:,2)/1e3, hh(:,4)/1e3, 'r-', 'LineWidth', 1.5);
            plot(ax, hh(end,2)/1e3, hh(end,4)/1e3, 'ro', 'HandleVisibility', 'off');
            if hh(end,1) >= t - 2 % live tracks only: where the track will be in 10 s
                lead = hh(end,[2 4]) + 10*hh(end,[3 5]);
                plot(ax, [hh(end,2) lead(1)]/1e3, [hh(end,4) lead(2)]/1e3, 'r-', 'LineWidth', 0.75, ...
                    'HandleVisibility', 'off');
            end
            text(ax, hh(end,2)/1e3 - 0.025*Rk, hh(end,4)/1e3 - 0.035*Rk, sprintf('%d', tracks(k).id), ...
                'Color', [0.7 0 0], 'FontSize', 7, 'HorizontalAlignment', 'right');
        else
            hN = plot(ax, hh(:,2)/1e3, hh(:,4)/1e3, 'g.');
        end
    end
    if ~isempty(hC), h(end+1) = hC; names{end+1} = 'Confirmed Tracks'; end
    if ~isempty(hN), h(end+1) = hN; names{end+1} = 'Tentative Tracks'; end

    grid(ax, 'on');
    axis(ax, 'equal');
    xlim(ax, [-0.75 0.75]*Rk);
    ylim(ax, [0 Rk]);
    xlabel(ax, 'x (km)');
    ylabel(ax, 'y (km)');
    title(ax, sprintf('Search and Track, t = %.1f s', t));
    if ~isempty(h)
        legend(ax, h, names, 'Location', 'southwest');
    end
    hold(ax, 'off');
end
