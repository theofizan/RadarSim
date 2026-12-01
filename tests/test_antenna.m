function tests = test_antenna
%TEST_ANTENNA Antenna pattern models against theory, and monopulse through the whole chain.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    tc.TestData.p = config.defaults();
end

function ant = make(tc, varargin)
    ant = config.derive(config.set(tc.TestData.p, varargin{:})).ant;
end

function testGaussianMatchesClassicFormula(tc)
    % the default model is the original Gaussian + floor pattern, so earlier results hold
    ant = make(tc);
    off = -10:0.1:10;
    g = abs(antenna.pattern(ant, off, 0)).^2;
    tc.verifyEqual(g, max(exp(-4*log(2)*(off/3).^2), 1e-3), 'AbsTol', 1e-12);
    tc.verifyEqual(ant.beamwidth, 3);
    tc.verifyEqual(ant.km, 1.6);
end

function testUniformArrayTheory(tc)
    % N = 16, half-wavelength spacing, uniform: 3 dB width 0.886 x 2/N rad, sidelobes -13.3 dB
    ant = make(tc, 'radar.antenna.type', 'array', 'radar.antenna.taper', 'uniform', ...
        'radar.antenna.element_exp', 0);
    tc.verifyEqual(ant.beamwidth, rad2deg(0.886 * 2/16), 'RelTol', 0.01);
    tc.verifyEqual(ant.psl_dB, -13.26, 'AbsTol', 0.2);
end

function testHammingApertureSidelobes(tc)
    ant = make(tc, 'radar.antenna.type', 'aperture', 'radar.antenna.taper', 'hamming');
    tc.verifyEqual(ant.beamwidth, 3, 'RelTol', 0.03);   % sized for the requested beamwidth
    tc.verifyLessThan(ant.psl_dB, -40);
end

function testElectronicScanBroadens(tc)
    ant = make(tc, 'radar.antenna.type', 'array', 'radar.antenna.element_exp', 0);
    bw45 = interp1(ant.cal(:,1), ant.cal(:,2), 45);
    tc.verifyEqual(bw45 / ant.beamwidth, 1/cosd(45), 'RelTol', 0.03);
    ant = make(tc, 'radar.antenna.type', 'array', 'radar.antenna.scan', 'mechanical');
    tc.verifyEqual(interp1(ant.cal(:,1), ant.cal(:,2), 45), ant.beamwidth, 'AbsTol', 1e-9);
end

function testArrayMonopulseThroughProcessor(tc)
    % target 2 deg off a beam scanned to 30 deg: the calibrated processor estimate is right
    rng(4);
    p = config.set(tc.TestData.p, 'radar.antenna.type', 'array', 'radar.antenna.elements', 24);
    hw = config.derive(p);
    wf = waveform.design(p.waveform.modes.search, hw, 'search');
    scn = scenarios.normalize(struct('targets', scene.target('range', 10e3, 'az', 32, 'rcs', 50)));
    world = scene.Scene(p, scn, hw);
    proc = sigproc.SignalProcessor(p, hw);
    dw = struct('id', 1, 'type', 'search', 'az', 30, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
    proc.calibrate(world.noiseOnly(dw, wf), wf);
    out = proc.process(world.transmitReceive(dw, wf), wf);
    [~, i] = max([out.dets.snr]);
    tc.verifyEqual(out.dets(i).az, 32, 'AbsTol', 0.25);
end
