function tests = test_sigproc
%TEST_SIGPROC Matched filter alignment, CFAR false alarm rate, MTI, and a point target
%   pushed through the scene and the processor.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    p = config.defaults();
    tc.TestData.p = p;
    tc.TestData.hw = config.derive(p);
    tc.TestData.wf = waveform.design(p.waveform.modes.search, tc.TestData.hw, 'search');
end

function testPulseCompressionPeakAtDelay(tc)
    wf = tc.TestData.wf;
    d = 700;
    x = zeros(1, wf.num_samples);
    x(d+1:d+wf.num_tx) = wf.tx;
    [~, i] = max(abs(sigproc.pulseCompress(x, wf)));
    tc.verifyEqual(i, d + 1);
end

function testCfarPfaOnWhiteNoise(tc)
    % i.i.d. exponential cells: the CA and OS thresholds are exact, so the measured Pfa should
    % match the design within counting noise
    rng(7);
    for type = {'CA', 'OS'}
        cfar = struct('type', type{1}, 'pfa', 1e-3, 'guard', [2 1], 'ref', [8 2], 'os_rank', 0.75);
        alpha = sigproc.cfarAlpha(cfar, 1, 64, 'none');
        n_cross = 0;
        n_cells = 0;
        for trial = 1:20
            P = -log(rand(2000, 64));
            [~, ~, noise, cross] = sigproc.cfar2d(P, cfar, alpha, 1, 0);
            tested = isfinite(noise);
            n_cross = n_cross + sum(cross(:) & tested(:));
            n_cells = n_cells + sum(tested(:));
        end
        pfa = n_cross / n_cells;
        tc.verifyGreaterThan(pfa, 0.75e-3, type{1});
        tc.verifyLessThan(pfa, 1.3e-3, type{1});
    end
end

function testMtiNullsStationary(tc)
    y = repmat(1 + 2j, 8, 5);
    tc.verifyEqual(sigproc.mtiFilter(y, '2pulse'), zeros(7, 5));
    tc.verifyEqual(sigproc.mtiFilter(y, '3pulse'), zeros(6, 5));
    tc.verifySize(sigproc.mtiFilter(y, 'none'), [8 5]);
end

function testPointTargetEndToEnd(tc)
    % one target at known range, velocity and angle: the processor must find it there
    rng(3);
    p = tc.TestData.p;
    hw = tc.TestData.hw;
    wf = tc.TestData.wf;
    R0 = 12345; az0 = 1.0; v_close = 40;
    scn = scenarios.normalize(struct('targets', scene.target('range', R0, 'az', az0, ...
        'vel', -v_close*[sind(az0) cosd(az0)], 'rcs', 1)));
    world = scene.Scene(p, scn, hw);
    proc = sigproc.SignalProcessor(p, hw);
    dw = struct('id', 1, 'type', 'search', 'az', 0, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
    proc.calibrate(world.noiseOnly(dw, wf), wf);
    out = proc.process(world.transmitReceive(dw, wf), wf);
    tc.assertNotEmpty(out.dets);
    [~, i] = max([out.dets.snr]);
    d = out.dets(i);
    R_mid = R0 - v_close * wf.duration/2;
    tc.verifyEqual(d.R, R_mid, 'AbsTol', 10);
    tc.verifyEqual(d.vel, v_close, 'AbsTol', wf.v_res);
    tc.verifyEqual(d.az, az0, 'AbsTol', 0.1);
    tc.verifyEqual(out.noise_rise_dB, 0, 'AbsTol', 0.3);
    tc.verifyLessThanOrEqual(numel(out.dets), 2); % no sidelobe detections
end

function testSidelobeCancellerRemovesAuxComponent(tc)
    rng(5);
    j = util.complexNoise(16, 400);
    x = 0.01*util.complexNoise(16, 400) + (3 - 2j) * j;
    [y, w] = sigproc.sidelobeCanceller(x, j);
    tc.verifyEqual(w, 3 - 2j, 'AbsTol', 0.01);
    tc.verifyLessThan(sum(abs(y(:)).^2), 1e-3 * sum(abs(x(:)).^2));
end

function testMergeBeamsKeepsStrongest(tc)
    d = sigproc.emptyDetections();
    d(1).R = 1e4; d(1).vel = 20; d(1).az = 1; d(1).snr = 100;
    d(2).R = 1e4 + 5; d(2).vel = 21; d(2).az = 3; d(2).snr = 400;
    d(3).R = 2e4; d(3).vel = 20; d(3).az = 1; d(3).snr = 50;
    m = sigproc.mergeBeams(d, config.defaults().proc.merge, 12, 3);
    tc.verifyEqual([m.snr], [400 50]);
end

function testPdMatchesCfarTheory(tc)
    % Swerling 1 target through the full chain vs the closed-form CA-CFAR Pd
    rng(12);
    out = metrics.pdTest([8 16], 200);
    tc.verifyEqual(out.pd, out.pd_theory, 'AbsTol', 0.1);
end

function testPerformanceCalculator(tc)
    perf = metrics.performance('baseline', 'plot', false, 'rcs', [1 10], 'pd', [0.5 0.9]);
    m = perf.modes(1);
    tc.verifyGreaterThan(m.R_det(:,1), m.R_det(:,2));        % lower Pd reaches further
    tc.verifyEqual(m.R_det(2,:) ./ m.R_det(1,:), 10^(1/4)*[1 1], 'RelTol', 1e-9); % R^4 law
    % the required SNR inverts the CA-CFAR Swerling 1 Pd formula
    S = util.undb(m.snr_req_dB);
    alpha = util.undb(m.cfar_alpha_dB);
    win = sigproc.cfarWindow(config.defaults().proc.cfar, m.wf.cfar_step);
    pd = (1 + alpha ./ (sum(win(:)) * (1 + S))).^(-sum(win(:)));
    tc.verifyEqual(pd, [0.5 0.9], 'AbsTol', 1e-9);
end

function testCompiledCoreMatchesMatlab(tc)
    % the C code generated from sigproc.processDwell (tools/build_mex.m) gives the same answer
    tc.assumeTrue(exist('processDwell_mex', 'file') == 3, 'MEX not built (run tools/build_mex).');
    rng(9);
    [p, scn] = config.build('sea_clutter', 'proc.use_mex', false);
    hw = config.derive(p);
    wf = waveform.design(p.waveform.modes.search, hw, 'search');
    world = scene.Scene(p, scn, hw);
    dw = struct('id', 1, 'type', 'search', 'az', 15, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
    cube = world.transmitReceive(dw, wf);
    for type = {'CA', 'GOCA', 'SOCA', 'OS'}
        proc = sigproc.SignalProcessor(config.set(p, 'proc.cfar.type', type{1}), hw);
        prm = proc.params(wf);
        a = cell(1, 8);
        b = cell(1, 8);
        [a{:}] = sigproc.processDwell(cube.sum, cube.del, prm);
        [b{:}] = processDwell_mex(cube.sum, cube.del, prm);
        tc.verifyEqual([b{1} b{2}], [a{1} a{2}], type{1});
        tc.verifyEqual(b{5}, a{5}, 'RelTol', 1e-9, type{1});
        tc.verifyEqual(b{6}, a{6}, 'RelTol', 1e-9, type{1});
    end
end
