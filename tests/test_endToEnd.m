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
