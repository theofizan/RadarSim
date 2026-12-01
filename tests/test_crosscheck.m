function tests = test_crosscheck
%TEST_CROSSCHECK RadarSim's blocks against independent MathWorks implementations.
%   Each test compares one of our hand-written blocks with the corresponding function or
%   System object of the Phased Array System, Radar or Sensor Fusion and Tracking Toolbox,
%   written by someone else from the same textbook definitions. A test is skipped (not
%   failed) when its toolbox is not installed, so the suite still runs on base MATLAB.
%
%   radar equation        hw.snr_const            vs radareqsnr
%   LFM pulse             waveform.generate       vs phased.LinearFMWaveform
%   matched filter        sigproc.pulseCompress   vs phased.MatchedFilter
%   ambiguity function    waveform.peakSidelobe   vs ambgfun (zero-Doppler cut)
%   CA-CFAR               sigproc.cfar2d          vs phased.CFARDetector2D
%   Swerling 1 detection  CA-CFAR Pd, large N     vs shnidman
%   Kalman filter         tracker.kfPredict/Update vs trackingKF
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    [p, ~] = config.build('campus');
    tc.TestData.p = p;
    tc.TestData.hw = config.derive(p);
end

function need(tc, product, fn)
    % product: license feature name, or '' when the function ships with several toolboxes
    ok = exist(fn) > 0; %#ok<EXIST> fn may be a function or a System object class
    if ok && ~isempty(product)
        ok = license('test', product) == 1;
    end
    tc.assumeTrue(ok, sprintf('%s not available', fn));
end

function testRadarEquation(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'radareqsnr');
    hw = tc.TestData.hw;
    r = tc.TestData.p.radar;
    R = [100; 500; 1500];
    rcs = 0.5;
    % per-sample SNR: pulse energy over one sample (tau = 1/fs) against k T0 F
    ref = radareqsnr(hw.lambda, R, r.Pt, 1/hw.fs, 'Gain', r.G_dB, 'RCS', rcs, ...
        'Ts', 290 * util.undb(r.NF_dB), 'Loss', r.loss_dB);
    ours = util.db(hw.snr_const * rcs ./ R.^4);
    tc.verifyEqual(ours, ref(:), 'AbsTol', 1e-6);
end

function testLfmPulse(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'phased.LinearFMWaveform');
    hw = tc.TestData.hw;
    m = tc.TestData.p.waveform.modes.search;
    lfm = phased.LinearFMWaveform('SampleRate', hw.fs, 'PulseWidth', m.tau, ...
        'SweepBandwidth', m.B, 'PRF', m.PRF, 'SweepInterval', 'Symmetric', 'NumPulses', 1);
    x = lfm();
    n = round(m.tau * hw.fs);
    ref = x(1:n).';
    ours = waveform.generate((0:n-1) / hw.fs, m);
    % same chirp up to a constant phase
    c = ours ./ ref;
    tc.verifyEqual(abs(c), ones(1, n), 'AbsTol', 1e-9);
    tc.verifyLessThan(max(abs(angle(c ./ c(1)))), 1e-6);
end

function testMatchedFilter(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'phased.MatchedFilter');
    hw = tc.TestData.hw;
    m = tc.TestData.p.waveform.modes.search;
    m.taper = 'none';
    wf = waveform.design(m, hw, 'x');
    rng(3);
    x = 0.1 * util.complexNoise(1, wf.num_samples);
    d = 40;
    x(d+1:d+wf.num_tx) = x(d+1:d+wf.num_tx) + wf.tx;
    ours = sigproc.pulseCompress(x, wf);
    mf = phased.MatchedFilter('Coefficients', conj(flipud(wf.ref(:))));
    y = mf([x(:); zeros(wf.num_tx, 1)]);
    % phased.MatchedFilter is a causal FIR: output k is our bin k - (num_tx - 1)
    ref = y(wf.num_tx:wf.num_tx + wf.num_samples - 1).';
    tc.verifyEqual(ours, ref, 'AbsTol', 1e-9 * max(abs(ref)));
    [~, i] = max(abs(ours));
    tc.verifyEqual(i, d + 1);
end

function testAmbiguityZeroDopplerCut(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'ambgfun');
    hw = tc.TestData.hw;
    m = tc.TestData.p.waveform.modes.search;
    m.taper = 'none';
    % at the radio's 20 MS/s (1.33 samples per 1/B) the samples straddle the sidelobe peaks;
    % 8x oversampled the untapered LFM shows its continuous -13.3 dB sinc sidelobe
    for fs = [hw.fs, 8*m.B]
        h = hw;
        h.fs = fs;
        h.dR = hw.c / (2*fs);
        wf = waveform.design(m, h, 'x');
        a = ambgfun(wf.tx(:), fs, fs / wf.num_tx, 'Cut', 'Doppler');   % the pulse as one PRI
        r = abs(a(:)').^2;
        r = r / max(r);
        [~, k] = max(r);
        lo = k; hi = k;
        while lo > 1 && r(lo-1) < r(lo), lo = lo - 1; end
        while hi < numel(r) && r(hi+1) < r(hi), hi = hi + 1; end
        r(lo:hi) = 0;
        psl_ref = util.db(max(r));
        psl_ours = util.db(waveform.peakSidelobe(wf.tx, wf.ref));
        tc.verifyEqual(psl_ours, psl_ref, 'AbsTol', 0.05, sprintf('fs %.0f MHz', fs/1e6));
    end
    tc.verifyEqual(psl_ours, -13.3, 'AbsTol', 0.4);
end

function testCaCfarMatchesPhasedDetector(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'phased.CFARDetector2D');
    % guard 0 in range and cfar_step 1: our window is then the toolbox's rectangular band
    cfar = struct('type', 'CA', 'pfa', 1e-4, 'guard', [0 1], 'ref', [6 2], 'os_rank', 0.75);
    alpha = sigproc.cfarAlpha(cfar, 1, 64, 'none');
    rng(11);
    P = -log(rand(120, 64));
    P(60, 30) = 60;
    P(80, 10) = 25;
    [ri, di, noise] = sigproc.cfar2d(P, cfar, alpha, 1, 0, false(1, 64));
    det = phased.CFARDetector2D('Method', 'CA', 'GuardBandSize', cfar.guard, ...
        'TrainingBandSize', cfar.ref, 'ProbabilityFalseAlarm', cfar.pfa, ...
        'ThresholdOutputPort', true, 'ThresholdFactor', 'Auto');
    L = cfar.guard + cfar.ref;
    [r, c] = ndgrid(L(1)+1:120-L(1), L(2)+1:64-L(2));   % cells whose window is inside the map
    [hit, thr] = det(P, [r(:) c(:)]');
    ours = alpha * noise(sub2ind(size(P), r(:), c(:)));
    tc.verifyEqual(ours, thr(:), 'RelTol', 1e-10);
    % our detector reports local peaks only; every one of them is a toolbox detection
    in = ri > L(1) & ri <= 120 - L(1) & di > L(2) & di <= 64 - L(2);
    cross = false(size(P));
    cross(sub2ind(size(P), r(hit), c(hit))) = true;
    tc.verifyTrue(all(cross(sub2ind(size(P), ri(in), di(in)))));
    tc.verifyTrue(cross(60, 30) && cross(80, 10));
end

function testSwerling1DetectionTheory(tc)
    need(tc, 'Phased_Array_System_Toolbox', 'shnidman');
    % single pulse Swerling 1, ideal threshold: Pd = Pfa^(1/(1+SNR)), which our CA-CFAR
    % relation Pd = (1 + alpha/(N(1+SNR)))^-N approaches as N grows (metrics.performance)
    pfa = 1e-6;
    for pd = [0.5 0.9]
        exact = util.db(log(pfa) / log(pd) - 1);
        tc.verifyEqual(shnidman(pd, pfa, 1, 1), exact, 'AbsTol', 0.6);   % Shnidman's fit: < 1 dB
        N = 1e5;
        alpha = N * (pfa^(-1/N) - 1);
        snr_ca = alpha / (N * (pd^(-1/N) - 1)) - 1;
        tc.verifyEqual(util.db(snr_ca), exact, 'AbsTol', 1e-3);
    end
end

function testKalmanFilter(tc)
    need(tc, '', 'trackingKF');   % Sensor Fusion and Tracking or Radar Toolbox
    q = 2;
    dt = 0.8;
    x0 = [100; 3; 400; -5];
    P0 = diag([25 100 25 100]);
    F1 = [1 dt; 0 1];
    Q1 = q^2 * [dt^3/3 dt^2/2; dt^2/2 dt];
    H = [1 0 0 0; 0 0 1 0];
    kf = trackingKF('MotionModel', 'Custom', 'StateTransitionModel', blkdiag(F1, F1), ...
        'MeasurementModel', H, 'ProcessNoise', blkdiag(Q1, Q1), 'State', x0, 'StateCovariance', P0);
    trk = struct('x', x0, 'P', P0, 't', 0);
    rng(5);
    for k = 1:5
        [z, Rm] = tracker.polarMeasurement(hypot(trk.x(1), trk.x(3)) + randn, atan2d(trk.x(1), trk.x(3)), 3, 0.5);
        trk = tracker.kfPredict(trk, trk.t + dt, q);
        predict(kf);
        kf.MeasurementNoise = Rm;
        trk = tracker.kfUpdate(trk, z, Rm);
        correct(kf, z);
        tc.verifyEqual(trk.x, kf.State, 'RelTol', 1e-9);
        tc.verifyEqual(trk.P, kf.StateCovariance, 'RelTol', 1e-7, 'AbsTol', 1e-9);
    end
end
