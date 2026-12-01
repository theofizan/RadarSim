function tests = test_scene
%TEST_SCENE Target definitions, kinematics and the front end's noise and jamming levels.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    p = config.defaults();
    tc.TestData.p = p;
    tc.TestData.hw = config.derive(p);
    tc.TestData.wf = waveform.design(p.waveform.modes.search, tc.TestData.hw, 'search');
end

function testRangeAzimuthStart(tc)
    t = scene.target('range', 10e3, 'az', 30);
    [R, az] = util.xy2polar(t.pos0);
    tc.verifyEqual([R az], [10e3 30], 'AbsTol', 1e-9);
end

function testSpeedHeading(tc)
    t = scene.target('pos', [0 1e4], 'speed', 100, 'heading', 90);
    [p, v] = scene.targetState(t, 2);
    tc.verifyEqual(v, [100; 0], 'AbsTol', 1e-9);
    tc.verifyEqual(p, [200; 1e4], 'AbsTol', 1e-9);
end

function testWaypoints(tc)
    t = scene.target('waypoints', [0 0 1e4; 10 1e3 1e4; 20 1e3 9e3]);
    [p, v] = scene.targetState(t, [0 5 10 15 25]);
    tc.verifyEqual(p(:,3), [1e3; 1e4], 'AbsTol', 1e-9);
    tc.verifyEqual(p(:,2), [500; 1e4], 'AbsTol', 1e-9);
    tc.verifyEqual(v(:,4), [0; -100], 'AbsTol', 1e-9);
    tc.verifyEqual(p(:,5), [1e3; 8.5e3], 'AbsTol', 1e-9); % keeps going after the last point
end

function testPathAtSpeed(tc)
    t = scene.target('path', [0 1e4; 3e3 1e4; 3e3 1.4e4], 'speed', 100);
    tc.verifyEqual(t.wp(:,1)', [0 30 70], 'AbsTol', 1e-9);
end

function testBadTargetOptions(tc)
    tc.verifyError(@() scene.target('range', 1e4), 'scene:target');
    tc.verifyError(@() scene.target('range', 1e4, 'az', 0, 'swerling', 5), 'scene:target');
    tc.verifyError(@() scene.target('range', 1e4, 'az', 0, 'colour', 'red'), 'scene:target');
    tc.verifyError(@() scene.jammer('type', 'SSJ'), 'scene:jammer');
end

function testUnitReceiverNoise(tc)
    rng(1);
    wf = tc.TestData.wf;
    world = scene.Scene(tc.TestData.p, scenarios.normalize(struct()), tc.TestData.hw);
    cube = world.noiseOnly(dwell(0, wf), wf);
    x = cube.sum(:, wf.num_tx+1:end);
    tc.verifyEqual(mean(abs(x(:)).^2), 1, 'AbsTol', 0.02);
    tc.verifyEqual(cube.sum(:, 1:wf.num_tx), zeros(wf.M, wf.num_tx)); % blanked while transmitting
end

function testTargetEchoPower(tc)
    % single pulse SNR per sample of an echo must follow the link budget
    rng(1);
    hw = tc.TestData.hw;
    wf = tc.TestData.wf;
    scn = scenarios.normalize(struct('targets', scene.target('range', 20e3, 'az', 0, 'rcs', 1)));
    world = scene.Scene(tc.TestData.p, scn, hw);
    clean = world.transmitReceive(dwell(0, wf), wf, struct('thermal', false));
    on = abs(clean.sum(1,:)) > 0;
    tc.verifyEqual(util.db(mean(abs(clean.sum(1,on)).^2)), hw.snr_ref_dB, 'AbsTol', 0.2);
    tc.verifyEqual(clean.del, 0*clean.del, 'AbsTol', 1e-12); % on boresight: no difference signal
end

function testJammerLevelFromJnr(tc)
    % a 40 dB J/N SOJ at 20 km on boresight raises the in-band noise density by 40 dB
    rng(1);
    hw = tc.TestData.hw;
    wf = tc.TestData.wf;
    scn = scenarios.normalize(struct('jammers', scene.jammer('type', 'SOJ', 'pos', [0 20e3], ...
        'jnr_dB', 40, 'Bj', hw.fs)));
    world = scene.Scene(tc.TestData.p, scn, hw);
    cube = world.transmitReceive(dwell(0, wf), wf, struct('thermal', false));
    x = cube.sum(:, wf.num_tx+1:end);
    tc.verifyEqual(util.db(mean(abs(x(:)).^2)), 40, 'AbsTol', 0.3);
end

function testSeaClutterPowerMatchesModel(tc)
    % mean clutter power after pulse compression vs the analytic CNR, for a mast (one range
    % fold, horizon inside R_max) and an aircraft (several folds)
    for h = [20 3000]
        rng(1);
        p = config.set(tc.TestData.p, 'env.sea_state', 3, 'radar.height', h);
        hw = config.derive(p);
        wf = waveform.design(p.waveform.modes.search, hw, 'search');
        world = scene.Scene(p, scenarios.normalize(struct()), hw);
        tc.verifyEqual(scene.sea.folds(world.sea, wf), 1 + 7*(h > 100), sprintf('folds, h = %d', h)); % horizon 18 km vs 226 km (capped at 8 folds)
        emp = zeros(1, wf.num_samples);
        n = 30;
        for i = 1:n
            cube = world.transmitReceive(dwell(5*i, wf), wf, struct('thermal', false));
            emp = emp + mean(abs(sigproc.pulseCompress(cube.sum, wf)).^2, 1) / wf.ref_energy / n;
        end
        ana = 0;
        for i = 1:n
            ana = ana + scene.sea.cnrCompressed(world.sea, hw, wf, 5*i) / n;
        end
        rows = wf.num_tx + 50 : wf.num_tx + 300; % strong clutter just past the blind zone
        tc.verifyEqual(util.db(mean(emp(rows))), util.db(mean(ana(rows))), 'AbsTol', 1.5, ...
            sprintf('clutter power, h = %d m', h));
    end
end

function testSecondTimeAroundEcho(tc)
    % a target 5 km past R_max shows up at 5 km, from the second pulse of the dwell on
    hw = tc.TestData.hw;
    wf = tc.TestData.wf;
    R = wf.R_max + 5e3;
    scn = scenarios.normalize(struct('targets', scene.target('range', R, 'az', 0, 'rcs', 1e3)));
    world = scene.Scene(tc.TestData.p, scn, hw);
    cube = world.transmitReceive(dwell(0, wf), wf, struct('thermal', false));
    tc.verifyEqual(max(abs(cube.sum(1,:))), 0);
    [~, i] = max(abs(sigproc.pulseCompress(cube.sum(2,:), wf)));
    tc.verifyEqual((i - 1) * wf.dR, R - wf.R_max, 'AbsTol', 2*wf.dR);
end

function testIqImbalanceImage(tc)
    % a tone through I/Q imbalance gets a mirror image at the exact predicted level
    p = config.set(tc.TestData.p, 'radar.iq_gain_imbalance_dB', 1, 'radar.iq_phase_imbalance_deg', 3);
    hw = config.derive(p);
    n = 0:1023;
    x = exp(1j*2*pi*100*n/1024);
    X = fft(scene.receiverImpairments(x, hw));
    measured = abs(X(1024-100+1))^2 / abs(X(101))^2;
    g = hw.iq_gain; ph = hw.iq_phase;
    predicted = abs(1 - g*exp(-1j*ph))^2 / abs(1 + g*exp(1j*ph))^2;
    tc.verifyEqual(util.db(measured), util.db(predicted), 'AbsTol', 0.01);
end

function testAdcQuantizesAndClips(tc)
    p = config.set(tc.TestData.p, 'radar.adc_bits', 8, 'radar.adc_headroom_dB', 20);
    hw = config.derive(p);
    x = complex(linspace(-20, 20, 1001), 0.3);
    y = scene.receiverImpairments(x, hw);
    step = 2*hw.adc_fs / 2^8;
    tc.verifyLessThanOrEqual(max(abs(real(y))), hw.adc_fs);
    frac = mod(real(y)/step, 1);
    tc.verifyLessThan(max(min(frac, 1 - frac)), 1e-9); % every sample on a quantization level
    tc.verifyEqual(numel(unique(real(y))), 2^8); % every code used once the ramp clips both ends
end

function testMonopulsePhaseErrorScalesAngle(tc)
    % a 30 deg sum/difference phase error scales the measured offset by cos(30 deg)
    rng(5);
    p = config.set(tc.TestData.p, 'radar.mono_phase_error_deg', 30);
    hw = config.derive(p);
    wf = tc.TestData.wf;
    scn = scenarios.normalize(struct('targets', scene.target('range', 10e3, 'az', 1, 'rcs', 100)));
    world = scene.Scene(p, scn, hw);
    proc = sigproc.SignalProcessor(p, hw);
    proc.calibrate(world.noiseOnly(dwell(0, wf), wf), wf);
    out = proc.process(world.transmitReceive(dwell(0, wf), wf), wf);
    [~, i] = max([out.dets.snr]);
    tc.verifyEqual(out.dets(i).az, cosd(30), 'AbsTol', 0.02);
end

function d = dwell(az, wf)
    d = struct('id', 1, 'type', 'search', 'az', az, 't0', 0, 'mode', wf.name, 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
end
