function fig = scenario(scn, varargin)
%SCENARIO Draw a scenario's geometry without running it.
%   viz.scenario('crossing')          by name
%   viz.scenario(scn, 'path', value)  scenario struct, with the same overrides as runScenario
%   Left: the whole coverage (search sector, instrumented range of the search waveform, blind
%   zone, radar horizon over the sea, stand-off jammers). Right: zoomed on the targets, with
%   each target's track over the run, start (o) and end (>) markers, a tick every 5 s, names,
%   RCS / Swerling case and appearance times.
    [p, scn] = config.build(scn, varargin{:});
    hw = config.derive(p);
    wf = waveform.design(p.waveform.modes.(p.waveform.assign.search), hw, 'search');
    T = p.sim.duration;
    fig = figure('Name', ['Scenario: ' scn.name], 'Position', [80 80 1250 600]);
    tl = tiledlayout(fig, 1, 5, 'TileSpacing', 'compact', 'Padding', 'compact');
    title(tl, sprintf('%s: %s', scn.name, scn.description), 'Interpreter', 'none', 'FontSize', 11);
    subtitle(tl, sprintf('%.0f s run', T), 'FontSize', 9);

    tracks = cell(1, numel(scn.targets));
    for k = 1:numel(scn.targets)
        tg = scn.targets(k);
        tt = linspace(min(tg.t_on, T), min(tg.t_off, T), 300);
        tracks{k} = struct('t', tt, 'pos', scene.targetState(tg, tt) / 1e3);
    end
    cols = lines(max(numel(scn.targets), 1));

    ax1 = nexttile(tl, [1 2]);
    drawScene(ax1, p, scn, wf, tracks, cols, false);
    Rk = wf.R_max/1e3;
    lim = Rk;
    for k = 1:numel(scn.jammers)
        if strcmp(scn.jammers(k).type, 'SOJ')
            lim = max(lim, 1.05*norm(scn.jammers(k).pos0)/1e3);
        end
    end
    xlim(ax1, [-0.8 0.8]*lim);
    ylim(ax1, [-0.05 1.05]*lim);
    title(ax1, 'Coverage', 'FontWeight', 'normal');

    ax2 = nexttile(tl, [1 3]);
    drawScene(ax2, p, scn, wf, tracks, cols, true);
    if ~isempty(tracks)
        allp = cell2mat(cellfun(@(s) s.pos, tracks, 'UniformOutput', false));
        lo = min(allp, [], 2);
        hi = max(allp, [], 2);
        pad = max(0.15*max(hi - lo), 0.8);
        c = (lo + hi)/2;
        half = max(hi - lo)/2 + pad;
        xlim(ax2, c(1) + [-1 1]*half*1.2);
        ylim(ax2, c(2) + [-1 1]*half);
    end
    title(ax2, 'Targets (o start, > end, dots every 5 s)', 'FontWeight', 'normal');
end

function drawScene(ax, p, scn, wf, tracks, cols, detail)
    hold(ax, 'on');
    Rk = wf.R_max/1e3;
    sec = p.sched.search_sector;
    a = linspace(sec(1), sec(2), 200);
    fill(ax, [0 Rk*sind(a) 0], [0 Rk*cosd(a) 0], [0.93 0.95 0.98], 'EdgeColor', [0.6 0.6 0.6], ...
        'DisplayName', sprintf('Search %g..%g deg, %.0f km', sec, Rk));
    rb = wf.R_blind/1e3;
    fill(ax, [0 rb*sind(a) 0], [0 rb*cosd(a) 0], [0.82 0.82 0.82], 'EdgeColor', 'none', ...
        'DisplayName', sprintf('Blind zone %.1f km', rb));
    for r = 5:5:Rk
        plot(ax, r*sind(a), r*cosd(a), ':', 'Color', [0.75 0.75 0.75], 'HandleVisibility', 'off');
    end
    if ~isempty(p.env.sea_state)
        Rh = sqrt(2*util.constants().ae*p.radar.height)/1e3;
        plot(ax, Rh*sind(a), Rh*cosd(a), '-.', 'Color', [0.2 0.5 0.8], 'DisplayName', ...
            sprintf('Horizon %.1f km (sea state %d)', Rh, p.env.sea_state));
    end
    for k = 1:numel(tracks)
        tg = scn.targets(k);
        s = tracks{k};
        plot(ax, s.pos(1,:), s.pos(2,:), '-', 'Color', cols(k,:), 'LineWidth', 1.6, 'DisplayName', ...
            sprintf('%s  %.1f m^2  SW%d', tg.name, tg.rcs, tg.swerling));
        plot(ax, s.pos(1,1), s.pos(2,1), 'o', 'Color', cols(k,:), 'MarkerFaceColor', cols(k,:), 'HandleVisibility', 'off');
        if detail
            plot(ax, s.pos(1,end), s.pos(2,end), 'Marker', '>', 'Color', cols(k,:), 'MarkerFaceColor', 'w', ...
                'HandleVisibility', 'off');
            tick = 5*ceil(s.t(1)/5):5:s.t(end);
            if ~isempty(tick)
                pt = interp1(s.t, s.pos', tick)';
                if size(pt, 1) == 1, pt = pt'; end
                plot(ax, pt(1,:), pt(2,:), '.', 'Color', cols(k,:), 'MarkerSize', 12, 'HandleVisibility', 'off');
            end
            lbl = tg.name;
            if tg.t_on > 0
                lbl = sprintf('%s (from %g s)', lbl, tg.t_on);
            end
            text(ax, s.pos(1,1), s.pos(2,1), ['  ' lbl], 'Color', cols(k,:)*0.75, 'FontSize', 9, ...
                'VerticalAlignment', 'bottom');
        end
    end
    for k = 1:numel(scn.jammers)
        j = scn.jammers(k);
        if strcmp(j.type, 'SOJ')
            plot(ax, j.pos0(1)/1e3, j.pos0(2)/1e3, 'mp', 'MarkerSize', 14, 'MarkerFaceColor', 'm', ...
                'DisplayName', sprintf('%s SOJ', j.name));
        else
            h = find(strcmp({scn.targets.name}, j.host), 1);
            ps = tracks{h}.pos(:,1);
            plot(ax, ps(1), ps(2), 'mo', 'MarkerSize', 16, 'LineWidth', 2, 'DisplayName', ...
                sprintf('%s SSJ on %s', j.name, j.host));
        end
    end
    plot(ax, 0, 0, 'ks', 'MarkerFaceColor', 'k', 'DisplayName', 'Radar');
    grid(ax, 'on');
    axis(ax, 'equal');
    xlabel(ax, 'x (km)');
    ylabel(ax, 'y (km)');
    if detail
        legend(ax, 'Location', 'bestoutside', 'FontSize', 8);
    end
end
