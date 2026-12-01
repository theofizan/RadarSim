function tests = test_campus
%TEST_CAMPUS The short-range SDR radar: leakage, ground clutter, receive gate, track while scan.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    [tc.TestData.p, tc.TestData.scn] = config.build('campus');
    tc.TestData.hw = config.derive(tc.TestData.p);
    wfm = waveform.WaveformManager(tc.TestData.p, tc.TestData.hw);
    tc.TestData.wf = wfm.get('search');
end

function d = dwell(az, wf)
    d = struct('id', 1, 'type', 'search', 'az', az, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
end

function testReceiveGate(tc)
    wf = tc.TestData.wf;
    tc.verifyEqual(wf.R_max, 1.6e3, 'AbsTol', wf.dR);          % recorded
    tc.verifyEqual(wf.R_amb, 299792458/(2*12.5e3), 'RelTol', 1e-3); % unambiguous, one PRI
    tc.verifyEqual(wf.num_samples, round(wf.R_max / wf.dR));
end

function testLeakageLevelAndCancelation(tc)
    % -60 dB of 1 W into the receiver is ~65 dB over the noise per sample; the zero-Doppler
    % canceler removes all but the phase jitter
    p = tc.TestData.p;
    hw = tc.TestData.hw;
    wf = tc.TestData.wf;
    tc.verifyEqual(20*log10(hw.leak), 10*log10(1e-6 / (hw.N0 * hw.fs)), 'AbsTol', 1e-9);
    world = scene.Scene(config.set(p, 'env.ground.on', false), scenarios.normalize(struct()), hw);
    cube = world.transmitReceive(dwell(0, wf), wf, struct('thermal', false, 'targets', false));
    y = sigproc.pulseCompress(cube.sum, wf);
    before = mean(abs(y(:)).^2);
    after = mean(abs(sigproc.mtiFilter(y, 'mean')).^2, 'all');
    tc.verifyLessThan(util.db(after / before), -45);  % jitter 0.2 deg rms -> ~ -49 dB
end

function testGroundClutterPower(tc)
    % simulated ground clutter power after compression matches the constant-gamma model
    rng(2);
    p = config.set(tc.TestData.p, 'env.ground.discretes', 0, 'radar.leakage_dB', -Inf);
    hw = config.derive(p);
    wf = tc.TestData.wf;
    % the clutter barely moves within a dwell (one independent look per cell), so average dwells
    world = scene.Scene(p, scenarios.normalize(struct()), hw);
    emp = 0;
    n = 8;
    for k = 1:n
        cube = world.transmitReceive(dwell(0, wf), wf, struct('thermal', false, 'targets', false));
        emp = emp + mean(abs(sigproc.pulseCompress(cube.sum, wf)).^2, 1) / wf.ref_energy / n;
    end
    ana = scene.ground.cnrCompressed(world.ground, hw, wf);
    rows = 30:150;
    tc.verifyEqual(util.db(mean(emp(rows))), util.db(mean(ana(rows))), 'AbsTol', 0.6);
end

function testCampusDetectsWalkersAndTracksWhileScanning(tc)
    res = runScenario('campus', 'sim.duration', 8, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false);
    names = res.target_names;
    walk = startsWith(names, 'Walker');
    tc.verifyGreaterThan(min(res.pd(walk)), 0.8);
    tc.verifyGreaterThan(res.pd(strcmp(names, 'Cyclist')), 0.8);
    tc.verifyEqual(res.track_dwells, 0);                   % track while scan: no revisit dwells
    tc.verifyGreaterThan(sum(res.coverage > 80), 3);
    tc.verifyLessThan(res.false_dets_per_dwell, 0.2);
end
