function tests = test_field
%TEST_FIELD Tools for the radio and field validation: the text configuration shared with the
%   C++ radar, recorded dwells, GPS truth and the empty-scene false alarm count.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    root = fileparts(fileparts(mfilename('fullpath')));
    addpath(root);
    tc.TestData.root = root;
    [p, ~] = config.build('campus');
    tc.TestData.p = p;
    tc.TestData.hw = config.derive(p);
end

function testTextConfigRoundTrip(tc)
    p = tc.TestData.p;
    hw = tc.TestData.hw;
    f = [tempname '.cfg'];
    c = onCleanup(@() delete(f));
    config.toText(p, f, hw);
    s = config.fromText(f);
    tc.verifyEqual(s.radar.fc, p.radar.fc);
    tc.verifyEqual(s.waveform.modes.search.tau, p.waveform.modes.search.tau, 'RelTol', 1e-15);
    tc.verifyEqual(s.waveform.modes.search.type, 'LFM');
    tc.verifyEqual(s.proc.cfar.type, p.proc.cfar.type);
    tc.verifyEqual(s.proc.cfar.guard, p.proc.cfar.guard);
    tc.verifyEmpty(s.radar.snr_override_dB);
    tc.verifyEqual(s.sched.max_track_dwells, Inf);
    tc.verifyEqual(s.radar.dc_offset_dB, -Inf);
    tc.verifyEqual(s.hw.ant.cal, hw.ant.cal, 'AbsTol', 1e-12);
    tc.verifyEqual(s.hw.dR, hw.dR, 'RelTol', 1e-15);
end

function testNpyRoundTrip(tc)
    f = [tempname '.npy'];
    c = onCleanup(@() delete(f));
    A = reshape(int16(-6:5), 2, 3, 2);
    util.writeNpy(f, A);
    tc.verifyEqual(util.readNpy(f), A);
    B = complex(rand(3, 4), rand(3, 4));
    util.writeNpy(f, B);
    tc.verifyEqual(util.readNpy(f), B);
    v = (1:5)';
    util.writeNpy(f, v, 'f4');
    tc.verifyEqual(util.readNpy(f), single(v));
end

function testRecordingReplaysThroughTheProcessor(tc)
    % the golden dwells are what a radio recording looks like: integer ADC codes + .cfg
    dir_name = fullfile(tc.TestData.root, 'cpp', 'test', 'golden', 'campus');
    tc.assumeTrue(isfile(fullfile(dir_name, 'dwell1.cfg')), 'golden vectors not exported');
    cubes = frontend.loadRecording(dir_name);
    tc.verifyGreaterThanOrEqual(numel(cubes), 1);
    p = tc.TestData.p;
    hw = tc.TestData.hw;
    wfm = waveform.WaveformManager(p, hw);
    proc = sigproc.SignalProcessor(p, hw);
    for k = 1:numel(cubes)
        cube = cubes{k};
        out = proc.process(cube, wfm.get(cube.dwell.mode));
        g = util.readNpy(fullfile(dir_name, sprintf('dwell%d_dets.npy', k)));
        tc.verifyEqual(numel(out.dets), size(g, 1));
        tc.verifyEqual([out.dets.R]', g(:,3), 'RelTol', 1e-9);
        tc.verifyEqual([out.dets.az]', g(:,6), 'AbsTol', 1e-9);
    end
end

function testGpsTargetGeometry(tc)
    % a point 500 m north and 300 m east of the radar, boresight bearing 30 deg
    origin = [28.6024 -81.2001];
    a = 6378137; f = 1/298.257223563; e2 = f*(2-f);
    phi = origin(1)*pi/180;
    Rn = a / sqrt(1 - e2*sin(phi)^2);
    Rm = Rn * (1 - e2) / (1 - e2*sin(phi)^2);
    lat = origin(1) + [500 600] / Rm * 180/pi;
    lon = origin(2) + [300 300] / (Rn*cos(phi)) * 180/pi;
    tgt = scene.gpsTarget([100 lat(1) lon(1); 110 lat(2) lon(2)], origin, 30, 't0', 100, ...
        'name', 'Walker', 'rcs', 0.5);
    tc.verifyEqual(tgt.name, 'Walker');
    pos = scene.targetState(tgt, 0);
    [R, az] = util.xy2polar(pos(1), pos(2));
    tc.verifyEqual(R, hypot(500, 300), 'AbsTol', 1e-6);
    tc.verifyEqual(az, atan2d(300, 500) - 30, 'AbsTol', 1e-9);
    [~, vel] = scene.targetState(tgt, 5);
    tc.verifyEqual(norm(vel), 10, 'RelTol', 1e-9);   % 100 m north in 10 s
end

function testFalseAlarmRateOnNoise(tc)
    % receiver noise only, through the 12-bit ADC, at a Pfa high enough to count in 20 dwells
    p = config.set(tc.TestData.p, 'proc.cfar.pfa', 1e-4);
    hw = config.derive(p);
    rng(4);
    ctrl = RadarController(p, hw);
    world = scene.Scene(p, scenarios.normalize(struct('name', 'empty', 'targets', [])), hw, ...
        ctrl.wfm.minRangeRes());
    wf = ctrl.wfm.forDwell('search');
    cubes = cell(1, 20);
    for k = 1:20
        cubes{k} = world.noiseOnly(ctrl.sched.makeDwell('search', 0, k*0.1), wf);
    end
    fa = metrics.falseAlarmRate(p, cubes, 'calibration', cubes(1));
    tc.verifyGreaterThan(fa.cells, 1e5);
    tc.verifyGreaterThan(fa.dets, 100);
    tc.verifyTrue(fa.pass, sprintf('Pfa %.2e vs design %.0e', fa.pfa, fa.pfa_design));
    tc.verifyLessThan(abs(mean(fa.noise_rise_dB)), 0.2);
end
