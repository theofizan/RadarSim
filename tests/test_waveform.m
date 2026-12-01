function tests = test_waveform
%TEST_WAVEFORM Pulse generation, designed waveform properties and the mode manager.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    tc.TestData.hw = config.derive(config.defaults());
end

function testUnitAmplitudeAllTypes(tc)
    for type = {'LFM', 'phase', 'LFM+phase', 'stepped LFM'}
        wf = waveform.design(waveform.mode('type', type{1}), tc.TestData.hw, 'x');
        tc.verifyEqual(abs(wf.tx), ones(1, wf.num_tx), 'AbsTol', 1e-12, type{1});
        tc.verifyEqual(wf.num_tx, round(wf.tau * tc.TestData.hw.fs));
    end
end

function testZeroOutsidePulse(tc)
    m = waveform.mode();
    s = waveform.generate([-1e-6, m.tau + 1e-6], m);
    tc.verifyEqual(s, [0 0]);
end

function testTaperedLfmSidelobes(tc)
    % Hamming-tapered LFM: peak range sidelobe well below -30 dB; untapered ~ -13 dB
    hw = tc.TestData.hw;
    wf = waveform.design(waveform.mode('type', 'LFM'), hw, 'lfm');
    tc.verifyEqual(wf.taper, 'hamming');
    tc.verifyLessThan(util.db(wf.psl), -30);
    wf = waveform.design(waveform.mode('type', 'LFM', 'taper', 'none'), hw, 'lfm');
    tc.verifyEqual(util.db(wf.psl), -13.3, 'AbsTol', 1.5);
end

function testBarkerSidelobes(tc)
    % Barker 13: peak sidelobe 1/13 in voltage = -22.3 dB (at integer-chip lags)
    hw = tc.TestData.hw;
    m = waveform.mode('type', 'phase', 'phase_code', 'Barker13', 'tau', 13*8/hw.fs, 'B', hw.fs/8);
    wf = waveform.design(m, hw, 'b13');
    r = abs(conv(wf.tx, conj(fliplr(wf.tx))));
    r = r / max(r);
    tc.verifyEqual(20*log10(max(r([1:wf.num_tx-8, wf.num_tx+8:end]))), -22.3, 'AbsTol', 0.2);
end

function testDopplerAxis(tc)
    wf = waveform.design(waveform.mode('PRF', 4e3, 'pulses', 64), tc.TestData.hw, 'x');
    tc.verifyEqual(numel(wf.vel), 64);
    tc.verifyEqual(wf.v_unamb, 4e3 * tc.TestData.hw.lambda / 4, 'RelTol', 1e-12);
    tc.verifyEqual(wf.vel(2) - wf.vel(1), wf.v_res, 'RelTol', 1e-9);
    tc.verifyEqual(wf.R_max, wf.num_samples * tc.TestData.hw.dR);
end

function testDopplerAxisFollowsFftshift(tc)
    % wf.vel must label the fftshifted Doppler bins: zero Doppler at bin floor(M/2)+1, for odd
    % pulse counts too, and a tone at bin k of the FFT lands on the bin wf.vel calls k*PRF/M
    for M = [31 32]
        wf = waveform.design(waveform.mode('PRF', 4e3, 'pulses', M), tc.TestData.hw, 'x');
        tc.verifyEqual(wf.vel(floor(M/2)+1), 0, sprintf('M = %d', M));
        k = 3;
        y = exp(2j*pi*k*(0:M-1)'/M);
        [~, b] = max(abs(fftshift(fft(y))));
        tc.verifyEqual(wf.vel(b), k * wf.PRF / M * tc.TestData.hw.lambda / 2, 'RelTol', 1e-12, ...
            sprintf('M = %d', M));
    end
end

function testModeValidation(tc)
    hw = tc.TestData.hw;
    tc.verifyError(@() waveform.checkMode(waveform.mode('B', 20e6), hw.fs, 'm'), 'config:invalid');
    tc.verifyError(@() waveform.checkMode(waveform.mode('tau', 150e-6), hw.fs, 'm'), 'config:invalid');
    tc.verifyError(@() waveform.mode('bandwidth', 1e6), 'waveform:mode');
end

function testManagerAssignsModes(tc)
    p = config.defaults();
    p.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, 'PRF', 4.5e3);
    wfm = waveform.WaveformManager(p, config.derive(p));
    tc.verifyEqual(wfm.forDwell('track').type, 'LFM');
    tc.verifyEqual(wfm.forDwell('search').type, 'LFM+phase');
    tc.verifyEqual(wfm.forDwell('hoj').name, 'track');
    tc.verifyEqual(height(wfm.summary()), 2);
    tc.verifyEqual(wfm.nextChannel(), 0); % no agility by default
end

function testExportRoundTrip(tc)
    wf = waveform.design(waveform.mode(), tc.TestData.hw, 'x');
    f = [tempname '.iq'];
    cleanup = onCleanup(@() delete(f));
    x = waveform.export(wf, f, 'span', 'pri', 'format', 'int16', 'scale', 0.5);
    tc.verifyEqual(numel(x), wf.num_samples);
    fid = fopen(f);
    v = fread(fid, Inf, 'int16');
    fclose(fid);
    y = complex(v(1:2:end), v(2:2:end)).' / 32767;
    tc.verifyEqual(y, 0.5*x, 'AbsTol', 1e-4);
    tc.verifyEqual(numel(waveform.export(wf, '', 'span', 'dwell')), wf.M * wf.num_samples);
end

function testAgilityStaysInBand(tc)
    p = config.set(config.defaults(), 'eccm.agile_channels', 8, 'eccm.agile_step', 10e6);
    wfm = waveform.WaveformManager(p, config.derive(p));
    f = arrayfun(@(~) wfm.nextChannel(), 1:200);
    tc.verifyLessThanOrEqual(max(abs(f)), 35e6 + 1);
    tc.verifyEqual(numel(unique(f)), 8);
end
