function tests = test_frontend
%TEST_FRONTEND The radar runs unchanged from recorded IQ, and makes the same decisions.
    tests = functiontests(localfunctions);
end

function setupOnce(~)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
end

function testReplayReproducesRun(tc)
    [p, scn] = config.build('baseline', 'sim.duration', 1.2, 'sched.search_sector', [-24 15]);
    hw = config.derive(p);
    rng(4);
    ctrl = RadarController(p, hw);
    rec = frontend.Recorder(scene.Scene(p, scn, hw));
    ctrl.calibrate(rec);
    t = 0;
    while t < p.sim.duration
        [~, t] = ctrl.runFrame(rec, t);
    end
    live = ctrl.tm.allTracks();
    tc.assertNotEmpty(live);

    rng(99); % different global stream: nothing on the radar side may depend on it
    ctrl2 = RadarController(p, hw);
    fe = frontend.Replay(rec.cubes);
    ctrl2.calibrate(fe);
    t = 0;
    while t < p.sim.duration
        [~, t] = ctrl2.runFrame(fe, t);
    end
    replay = ctrl2.tm.allTracks();
    tc.verifyEqual(numel(replay), numel(live));
    tc.verifyEqual(arrayfun(@(k) replay(k).hist, 1:numel(replay), 'UniformOutput', false), ...
        arrayfun(@(k) live(k).hist, 1:numel(live), 'UniformOutput', false));
    tc.verifyEqual(fe.remaining(), 0);
end

function testReplayDetectsDivergence(tc)
    p = config.defaults();
    hw = config.derive(p);
    wf = waveform.design(p.waveform.modes.search, hw, 'search');
    dw = struct('id', 1, 'type', 'search', 'az', 0, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
    cube = struct('sum', [], 'del', [], 'aux', [], 'dwell', dw);
    fe = frontend.Replay({cube});
    dw.az = 3;
    tc.verifyError(@() fe.transmitReceive(dw, wf), 'frontend:replayMismatch');
end
