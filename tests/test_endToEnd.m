function tests = test_endToEnd
%TEST_ENDTOEND Short full runs: the radar must find and hold every baseline target.
    tests = functiontests(localfunctions);
end

function setupOnce(~)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
end

function testBaselineTracksAllTargets(tc)
    res = runScenario('baseline', 'sim.duration', 6, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false);
    tracked = unique(res.scores.Target(~res.scores.False));
    tc.verifyEqual(numel(tracked), 5);
    tc.verifyEqual(res.false_conf_tracks, 0);
    tc.verifyGreaterThan(min(res.coverage), 90);
    tc.verifyGreaterThan(min(res.pd), 0.95);
    tc.verifyLessThan(max(res.scores.RMS_pos_err_m), 50);
end

function testCustomScenarioStruct(tc)
    scn.name = 'one';
    scn.targets = scene.target('range', 12e3, 'az', 5, 'speed', 150, 'heading', 180, 'rcs', 2);
    scn.params.sim.duration = 3;
    scn.params.sched.search_sector = [-15 15];
    res = runScenario(scn, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false);
    tc.verifyEqual(res.scores.Target(~res.scores.False), {'T1'});
end

function testSeparateTrackWaveform(tc)
    % track dwells on a different mode (shorter LFM, other PRF) still hold the track
    scn = scenarios.baseline();
    scn.params.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 5e6, ...
        'PRF', 4e3, 'pulses', 32);
    res = runScenario(scn, 'sim.duration', 5, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false);
    tc.verifyEqual(numel(unique(res.scores.Target(~res.scores.False))), 5);
    tc.verifyGreaterThan(res.track_dwells, 0);
end

function testVisualsRun(tc)
    % smoke test of the figures: console, PPI, timeline, scenario preview, waveforms
    tc.assumeTrue(usejava('jvm'), 'Figures need the JVM.');
    [p, scn] = config.build('ssj', 'sim.duration', 0.6);
    hw = config.derive(p);
    ctrl = RadarController(p, hw);
    world = scene.Scene(p, scn, hw);
    ctrl.calibrate(world);
    con = viz.Console(world, ctrl, scn);
    cleanup = onCleanup(@() close('all'));
    t = 0;
    while t < p.sim.duration
        [frame, t] = ctrl.runFrame(world, t);
        con.update(frame, t, zeros(0, 3));
    end
    tc.verifyTrue(con.isOpen());
    res = runScenario('baseline', 'sim.duration', 1, 'sim.live_plot', false, 'sim.verbose', false);
    viz.timeline(res);
    viz.scenario('maneuver');
    viz.waveforms();
    tc.verifyGreaterThanOrEqual(numel(findobj('Type', 'figure')), 6);
end

function testScenarioEditor(tc)
    % drive the editor through its methods, as the mouse callbacks do
    tc.assumeTrue(usejava('jvm'), 'Figures need the JVM.');
    ed = viz.ScenarioEditor('baseline');
    cleanup = onCleanup(@() close(ed.fig));
    ed.addPoint(-5e3, 18e3);
    ed.addPoint(-2e3, 15e3);
    ed.setProperty('name', 'Inbound');
    ed.setProperty('speed', 250);
    ed.newTarget();
    ed.addPoint(6e3, 10e3);          % one point: stationary
    ed.setProperty('rcs', 20);
    ed.newTarget();
    ed.addPoint(0, 20e3);
    ed.undoPoint();                  % nothing left on the third target: it is dropped
    scn = ed.scenario();
    tc.verifyEqual({scn.targets.name}, {'Inbound', 'T2'});
    [p0, v] = scene.targetState(scn.targets(1), 0);
    tc.verifyEqual(p0, [-5e3; 18e3], 'AbsTol', 1e-6);
    tc.verifyEqual(norm(v), 250, 'RelTol', 1e-9);
    tc.verifyEqual(scn.targets(2).rcs, 20);
    tc.verifyEqual(scene.targetState(scn.targets(2), 7), [6e3; 10e3]);
    f = [tempname '.json'];
    ed.save(f);
    back = scenarios.load(f);
    delete(f);
    tc.verifyEqual(numel(back.targets), 2);
    res = runScenario(scn, 'sim.duration', 2, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false);
    tc.verifyEqual(numel(res.coverage), 2);
end

function testStaggeredPrfFillsBlindSpeed(tc)
    % 250 m/s closing is the 3-pulse MTI's first blind speed at PRF 5 kHz: invisible on one
    % PRF, seen on the 5.6 kHz dwells of a staggered mode
    scn.name = 'blind';
    scn.targets = scene.target('range', 12e3, 'az', 0, 'speed', 250, 'heading', 180, 'rcs', 2);
    scn.params.proc.mti = '3pulse';
    scn.params.sched.search_sector = [-6 6];
    q = {'sim.duration', 3, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false};
    single = runScenario(scn, q{:});
    stag = runScenario(scn, q{:}, 'waveform.modes.search.PRF', [5e3 5.6e3], ...
        'waveform.modes.track.PRF', [5e3 5.6e3]);
    tc.verifyEqual(single.pd, 0);
    tc.verifyGreaterThan(stag.pd, 0.3);
    tc.verifyLessThan(stag.pd, 0.7);              % only the 5.6 kHz dwells see it
    tc.verifyGreaterThan(stag.coverage, 80);
    tc.verifyEqual(height(stag.modes), 4);       % search, search_prf2, track, track_prf2
end

function testVideoRecording(tc)
    % a short run recorded at 10 Hz: one frame per 0.1 s of simulated time
    tc.assumeTrue(usejava('jvm'), 'Figures need the JVM.');
    f = [tempname '.mp4'];
    cleanup = onCleanup(@() delete(f));
    runScenario('baseline', 'sim.duration', 1.5, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false, 'sim.video', f);
    tc.assertTrue(exist(f, 'file') == 2);
    v = VideoReader(f);
    tc.verifyEqual(v.FrameRate, 10, 'AbsTol', 0.01);
    tc.verifyEqual(v.Duration, 1.5, 'AbsTol', 0.25);
end
