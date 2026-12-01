function wf = design(m, hw, name)
%DESIGN Build everything the scene and the processor need for one waveform mode.
%   wf = waveform.design(m, hw, name)
%     m    mode struct (waveform.mode); for a staggered mode, its first PRF
%     hw   hardware from config.derive (sample rate, wavelength)
%
%   Pulse: tx (transmitted samples), ref (matched filter reference, tapered for LFM),
%          H = conj(FFT(ref)) for fast convolution, eval(t) the analytic pulse.
%   Dwell: PRI, M pulses, num_samples per PRI, unambiguous range and velocity, the
%          Doppler velocity axis, resolution.
%   Processing aids: psl (worst range sidelobe over fractional delays), cfar_step
%          (range bin spacing of ~independent noise after the matched filter),
%          acf2 / ref_energy (clutter power after compression).
%
%   Ref: [Richards14] ch. 4, [Levanon04] (docs/references.md)
    if nargin < 3
        name = m.type;
    end
    m.PRF = m.PRF(1); % a staggered mode is designed one PRF at a time (WaveformManager)
    wf.name = name;
    wf.mode = m;
    wf.type = m.type;
    wf.tau = m.tau;
    wf.B = m.B;
    wf.PRF = m.PRF;
    wf.PRI = 1 / m.PRF;
    wf.M = m.pulses;
    wf.duration = wf.M * wf.PRI;
    wf.fs = hw.fs;
    wf.dR = hw.dR;
    wf.R_amb = round(wf.PRI * hw.fs) * hw.dR;  % unambiguous range (m), one PRI
    win = wf.PRI;
    if ~isempty(m.rx_window)
        win = min(m.rx_window, wf.PRI);     % range gate: only the start of each PRI is recorded
    end
    wf.num_samples = round(win * hw.fs);
    wf.num_tx = round(m.tau * hw.fs);
    wf.R_max = wf.num_samples * hw.dR;      % instrumented range (m), = R_amb without a range gate
    wf.R_blind = wf.num_tx * hw.dR;         % receiver is off while transmitting
    wf.range_res = hw.c / (2*m.B);
    wf.lambda = hw.lambda;
    wf.v_unamb = m.PRF * hw.lambda / 4;     % +/- (m/s)
    wf.v_res = hw.lambda / (2 * wf.duration);
    fd = ((0:wf.M-1) - floor(wf.M/2)) * m.PRF / wf.M;  % fftshift order: zero Doppler at bin floor(M/2)+1
    wf.vel = fd * hw.lambda / 2;            % closing velocity of each Doppler bin (m/s)
    wf.duty = m.tau * m.PRF;

    wf.eval = @(t) waveform.generate(t, m);
    t = (0:wf.num_tx-1) / hw.fs;
    wf.tx = wf.eval(t);
    wf.taper = m.taper;
    if strcmp(m.taper, 'auto')
        wf.taper = 'none';
        if strcmp(m.type, 'LFM')
            wf.taper = 'hamming'; % tapering makes the phase codes worse
        end
    end
    wf.ref = wf.tx;
    if strcmp(wf.taper, 'hamming')
        wf.ref = wf.tx .* util.hammingWindow(wf.num_tx).';
    end
    wf.Nfft = 2^nextpow2(wf.num_samples + wf.num_tx);
    wf.H = conj(fft(wf.ref, wf.Nfft));
    wf.TX = fft(wf.tx, wf.Nfft);
    wf.ref_energy = sum(abs(wf.ref).^2);
    wf.acf2 = abs(conv(wf.tx, conj(fliplr(wf.ref)))).^2;
    wf.pc_gain = abs(sum(wf.tx .* conj(wf.ref)))^2 / wf.ref_energy; % SNR gain of the matched filter

    % peak sidelobe, worst case over fractional sample delays (used by the sidelobe blanker)
    wf.psl = 0;
    for d = 0:0.1:0.9
        tx_d = wf.eval((0:wf.num_tx) / hw.fs - d/hw.fs);
        wf.psl = max(wf.psl, waveform.peakSidelobe(tx_d, wf.ref));
    end

    % noise out of the matched filter is correlated over the filter's autocorrelation,
    % so CFAR reference cells are spaced far enough apart to be ~independent
    rr = abs(conv(wf.ref, conj(fliplr(wf.ref))));
    rr = rr(wf.num_tx:end) / rr(wf.num_tx);
    wf.cfar_step = find(rr < 0.2, 1) - 1;
    if isempty(wf.cfar_step)
        wf.cfar_step = 1;
    end
end
