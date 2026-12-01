function res = runScenario(scn, varargin)
%RUNSCENARIO Run a search-and-track scenario end to end and score it against the truth.
%   res = runScenario('baseline')
%   res = runScenario('sea_clutter', 'proc.cfar.type', 'CA', 'sim.live_plot', false)
%   res = runScenario(scn)                 scenario struct (see +scenarios/template.m)
%   res = runScenario('my_case.json')      scenario file (see scenarios.fromFile)
%
%   Name-value pairs override any parameter by its dotted path in config.defaults.
%   scenarios.list() shows the available scenarios; viz.scenario(name) draws one.
%
%   Pipeline: scene.Scene (truth + RF front end) <-> RadarController (scheduler, waveform
%   manager, signal processor, track manager). The controller never sees the truth; this
%   function is the only place the two meet, to score the radar.
%
%   res fields (main ones)
%     scores              table, one row per ever-confirmed track (metrics.trackScores)
%     pd, pd_opp          search Pd per target over dwells with it in the 3 dB beam
%     coverage            % of time each target is held by a confirmed track
%     false_dets_per_dwell, false_conf_tracks, dropped_tentative
%     search_dwells, track_dwells, hoj_dwells, sim_time, runtime
%     strobes, last_scan, jam_rise_mean/max, strobe_err, R_bt, hoj_log/rms/held
%     pfa, diag           CFAR Pfa test and clutter statistics (when enabled)
%     tracks, det_log     all tracks; merged search detections [t x y]
%     dwell_log           table, one row per dwell: t0, az, type, track_id, duration, detections
%     p, scn, hw, modes   the resolved parameters, scenario, hardware and waveform table

    tic;
    [p, scn] = config.build(scn, varargin{:});
    if ~isempty(p.sim.seed)
        rng(p.sim.seed);
    end
    hw = config.derive(p);
    ctrl = RadarController(p, hw);
    world = scene.Scene(p, scn, hw, ctrl.wfm.minRangeRes());
    ctrl.calibrate(world);
    if p.sim.verbose
        metrics.printSetup(ctrl, world, scn);
    end

    res.name = scn.name;
    res.p = p;
    res.scn = scn;
    res.hw = hw;
    res.modes = ctrl.wfm.summary();
    res.target_names = {world.targets.name};

    % optional diagnostics
    res.pfa = [];
    if p.sim.pfa_test_dwells > 0
        res.pfa = metrics.pfaTest(ctrl, world, p.sim.pfa_test_dwells, p.sim.pfa_test_cfar);
        if p.sim.verbose
            fprintf('Empirical Pfa over %d no-target dwells (design %.0e):\n', p.sim.pfa_test_dwells, p.proc.cfar.pfa);
            for k = 1:numel(res.pfa.types)
                fprintf('  %-5s overall %.2e (%d / %d cells), clutter ridge %.2e (%d / %d cells)\n', ...
                    res.pfa.types{k}, res.pfa.overall(k), res.pfa.counts(k,1), res.pfa.counts(k,2), ...
                    res.pfa.clutter(k), res.pfa.counts(k,3), res.pfa.counts(k,4));
            end
        end
    end
    res.diag = [];
    if p.sim.clutter_diag && world.sea.on
        res.diag = metrics.clutterStats(ctrl, world, p.sim.diag_az);
        if p.sim.verbose
            d = res.diag;
            fprintf(['Clutter amplitude over %.1f-%.1f km: K shape model %.2f, moment fit per cell %.2f, ' ...
                'after pulse compression %.2f (%d samples)\n'], d.z_window/1e3, d.nu_model, d.nu_fit_cell, ...
                d.nu_fit, d.n_samples);
        end
    end

    % ---- main loop
    nt = numel(world.targets);
    pd_hit = zeros(1, nt);
    pd_opp = zeros(1, nt);
    n_false = 0;
    n_dw = struct('search', 0, 'track', 0, 'hoj', 0);
    det_log = zeros(0, 3);
    dw_log = zeros(0, 5);   % t0, az, type (1 search, 2 track, 3 hoj), track id, duration
    dw_ndet = zeros(0, 1);
    strobe_log = zeros(0, 4); % every search dwell: t0, beam az, noise floor rise (dB), strobe az
    type_code = struct('search', 1, 'track', 2, 'hoj', 3);
    hoj_log = zeros(0, 2 + numel(world.jammers)); % [t, angle track az, true jammer az...]
    example = [];
    R_max = ctrl.wfm.forDwell('search').R_max;
    live = p.sim.live_plot && usejava('desktop');
    console = live && strcmp(p.sim.display, 'console');
    if console
        con = viz.Console(world, ctrl, scn);
    end
    show = [];   % fast live display and/or video (viz.RunDisplay)
    if (live && ~console) || ~isempty(p.sim.video)
        % on a desktop the video window is shown: capturing a visible window is much faster
        show = viz.RunDisplay(world, ctrl, scn, 'visible', usejava('desktop'), 'video', p.sim.video, ...
            'fps', p.sim.video_fps, 'period', p.sim.live_interval, 'size', p.sim.video_size);
    end

    t = 0;
    t_plot = -Inf;
    hoj_az = NaN;
    while t < p.sim.duration
        [frame, t] = ctrl.runFrame(world, t);
        for rec = frame.dwells
            n_dw.(rec.dwell.type) = n_dw.(rec.dwell.type) + 1;
            dw_log(end+1,:) = [rec.dwell.t0, rec.dwell.az, type_code.(rec.dwell.type), ...
                rec.dwell.track_id, rec.dwell.duration]; %#ok<AGROW>
            dw_ndet(end+1,1) = numel(rec.dets); %#ok<AGROW>
            if ~strcmp(rec.dwell.type, 'search')
                continue
            end
            strobe_log(end+1,:) = [rec.dwell.t0, rec.dwell.az, rec.noise_rise_dB, rec.strobe_az]; %#ok<AGROW>
            wf = ctrl.wfm.get(rec.dwell.mode);
            tr = world.truth(rec.dwell.t0 + wf.duration/2);
            [hit, opp, nf] = metrics.scoreDwell(rec.dets, tr, rec.dwell.az, wf, hw, p.sim.score);
            pd_hit = pd_hit + hit;
            pd_opp = pd_opp + opp;
            n_false = n_false + nf;
            if ~isempty(rec.dets) && (isempty(example) || max([rec.dets.snr]) > max([example.dets.snr]))
                example = rec;
            end
        end
        for d = frame.search_dets
            det_log(end+1,:) = [d.t, d.R*sind(d.az), d.R*cosd(d.az)]; %#ok<AGROW>
        end
        hoj_az = frame.hoj_az;
        if isfinite(frame.hoj_az)
            jaz = arrayfun(@(k) world.jammerAz(k, t), 1:numel(world.jammers));
            hoj_log(end+1,:) = [t, frame.hoj_az, jaz]; %#ok<AGROW>
        end
        if ~isempty(show)
            show.update(frame, t, det_log);
        end
        if console && con.isOpen() && t - t_plot >= p.sim.live_interval
            con.update(frame, t, det_log);
            drawnow limitrate;
            t_plot = t;
        end
    end
    if ~isempty(show)
        show.update(frame, t, det_log, true); % last frame
        show.close();
        if ~isempty(p.sim.video) && p.sim.verbose
            fprintf('Video: %s (%d frames at %g fps)\n', p.sim.video, show.frames, p.sim.video_fps);
        end
        if strcmp(show.fig.Visible, 'off')
            close(show.fig);
        end
    end

    % ---- scoring
    all_tracks = ctrl.tm.allTracks();
    [res.scores, err] = metrics.trackScores(all_tracks, world, p.sim.score.false_track_R);
    res.pd = pd_hit ./ max(pd_opp, 1);
    res.pd_opp = pd_opp;
    res.coverage = metrics.coverage(all_tracks, world, t, 2, p.sim.score.coverage_R);
    res.false_dets_per_dwell = n_false / max(n_dw.search, 1);
    res.false_conf_tracks = sum(res.scores.False);
    res.dropped_tentative = sum(~arrayfun(@(t) any(t.hist(:,6)), all_tracks));
    res.search_dwells = n_dw.search;
    res.track_dwells = n_dw.track;
    res.hoj_dwells = n_dw.hoj;
    res.sim_time = t;
    res.tracks = all_tracks;
    res.det_log = det_log;
    names = ["search"; "track"; "hoj"];
    res.dwell_log = table(dw_log(:,1), dw_log(:,2), names(dw_log(:,3)), dw_log(:,4), dw_log(:,5), dw_ndet, ...
        'VariableNames', {'t0', 'az', 'type', 'track_id', 'duration', 'detections'});
    res.strobes = strobe_log;
    res.last_scan = sortrows(ctrl.lastScan(), 2);
    res.last_scan = res.last_scan(:, 2:3);
    res.jam_rise_mean = mean(strobe_log(:,3));
    res.jam_rise_max = max(strobe_log(:,3));

    % jamming: burn-through, strobe bearing error, home-on-jam
    res.R_bt = NaN;
    res.strobe_err = NaN;
    jam_az = [];
    if ~isempty(world.jammers)
        jam_az = arrayfun(@(k) world.jammerAz(k, t), 1:numel(world.jammers));
        [~, ipk] = max(res.last_scan(:,2));
        res.strobe_err = res.last_scan(ipk,1) - jam_az(1);
        k = find(strcmp({world.jammers.type}, 'SSJ'), 1);
        if ~isempty(k)
            h = find(strcmp({world.targets.name}, world.jammers(k).host), 1);
            res.R_bt = metrics.burnThrough(world, k, ctrl.wfm.forDwell('search'), world.targets(h).rcs);
        end
    end
    res.hoj_log = hoj_log;
    res.hoj_rms = NaN;
    res.hoj_held = 0;
    if ~isempty(hoj_log)
        e = hoj_log(:,2) - hoj_log(:,3);
        res.hoj_rms = sqrt(mean(e.^2));
        tc = 2:0.25:t;
        held = false(size(tc));
        for i = 1:size(hoj_log, 1)
            if abs(e(i)) < 1
                held(tc >= hoj_log(i,1) & tc < hoj_log(i,1) + 1) = true;
            end
        end
        res.hoj_held = 100 * mean(held);
    end
    res.runtime = toc;

    if p.sim.verbose
        printResults(res);
    end

    % ---- figures
    if p.sim.make_plots
        f = figure('Name', ['PPI: ' scn.name], 'Position', [100 100 800 700]);
        viz.ppi(gca(f), world, ctrl.tm.displayTracks(), det_log, t, ctrl.sched.search_az, R_max, ...
            ctrl.lastScan(), hoj_az);
        if ~isempty(example)
            wf = ctrl.wfm.get(example.dwell.mode);
            viz.rangeDoppler(example, wf, ctrl.proc.cal.(wf.name));
        end
        if height(res.scores) > 0
            viz.trackErrors(res.scores, err);
        end
        if ~isempty(res.diag)
            viz.clutterDiagnostics(res.diag);
        end
        if ~isempty(world.jammers)
            viz.jamStrobes(ctrl.lastScan(), jam_az, sprintf(' (%s)', scn.name));
        end
    end
end

function printResults(res)
    fprintf('\nSimulated %.1f s in %.1f s: %d search, %d track, %d home-on-jam dwells\n', res.sim_time, ...
        res.runtime, res.search_dwells, res.track_dwells, res.hoj_dwells);
    fprintf('\n--- Confirmed tracks ---\n');
    if height(res.scores) > 0
        good = res.scores(~res.scores.False, :);
        disp(good(:, 1:6));
    else
        fprintf('  none\n');
    end
    names = res.target_names;
    tracked = unique(res.scores.Target(~res.scores.False));
    fprintf('Targets tracked: %d of %d\n', numel(tracked), numel(names));
    fprintf('Confirmed false tracks (RMS error > %g m): %d\n', res.p.sim.score.false_track_R, res.false_conf_tracks);
    fprintf('Tentative tracks dropped (false alarms or lost): %d\n', res.dropped_tentative);
    fprintf('False search detections per dwell: %.2f\n', res.false_dets_per_dwell);
    fprintf('\n  %-10s %10s %12s\n', 'Target', 'Search Pd', 'Coverage(%)');
    for k = 1:numel(names)
        pd = sprintf('%.2f', res.pd(k));
        if res.pd_opp(k) == 0
            pd = '-';
        end
        fprintf('  %-10s %10s %12.0f\n', names{k}, pd, res.coverage(k));
    end
    if ~isempty(res.strobes)
        fprintf('\nNoise floor rise over search beams: mean %.1f dB, max %.1f dB\n', res.jam_rise_mean, res.jam_rise_max);
    end
    if isfinite(res.R_bt)
        fprintf('Burn-through range ~%.1f km\n', res.R_bt/1e3);
    end
    if isfinite(res.strobe_err)
        fprintf('Strongest jam strobe %.1f deg from the jammer\n', res.strobe_err);
    end
    if ~isempty(res.hoj_log)
        fprintf('Home-on-jam: %d dwells, bearing RMS error %.2f deg, angle track held %.0f%% of the time\n', ...
            res.hoj_dwells, res.hoj_rms, res.hoj_held);
    end
end
