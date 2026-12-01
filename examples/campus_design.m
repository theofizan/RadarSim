%% Campus SDR radar: why this waveform (docs/campus_radar.md)
% Four panels from the parameters alone (no scenario run):
%   1. link budget: SNR in the range-Doppler cell vs range for a small drone, a person and a
%      car, against the CFAR's Swerling 1 requirement and the receive gate
%   2. dynamic range at the ADC: noise, quantization, leakage, clutter and target per sample
%   3. range response: Hamming-tapered 15 MHz LFM through the matched filter
%   4. Doppler after the canceler: a walker at 1.4 m/s against calm and windy foliage
% Prints the numbers behind them. Saves docs/img/campus_design.png when run with save_png = true.
if ~exist('save_png', 'var'), save_png = false; end
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

[p, scn] = config.build('campus');
hw = config.derive(p);
wfm = waveform.WaveformManager(p, hw);
wf = wfm.forDwell('search');
perf = metrics.performance('campus', 'plot', false, 'rcs', [0.02 0.5 10]);
m1 = perf.modes(1);
Gp = util.undb(m1.Gp_dB);
L = util.undb(perf.loss_dB);

f = figure('Name', 'Campus radar design', 'Position', [80 80 1250 820], 'Color', 'w');
tiledlayout(f, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

% 1. link budget
nexttile;
R = linspace(50, 2500, 500);
names = {'drone 0.02 m^2', 'person 0.5 m^2', 'car 10 m^2'};
cols = lines(3);
hold on;
for k = 1:3
    snr = hw.snr_const * perf.rcs(k) * Gp ./ (L * R.^4);
    plot(R, util.db(snr), 'Color', cols(k,:), 'LineWidth', 1.6, 'DisplayName', names{k});
end
for j = 1:numel(perf.pd)
    yline(m1.snr_req_dB(j), '--', sprintf('P_d %.1f, P_{fa} %.0e', perf.pd(j), p.proc.cfar.pfa), ...
        'HandleVisibility', 'off', 'LabelHorizontalAlignment', 'left');
end
xline(wf.R_max, ':', 'receive gate', 'HandleVisibility', 'off', 'LabelVerticalAlignment', 'bottom');
grid on;
xlabel('Range (m)');
ylabel('SNR in range-Doppler cell (dB)');
title(sprintf('Link budget: %g W, %g dBi, NF %g dB, %.0f dB processing gain, %g dB losses', ...
    p.radar.Pt, p.radar.G_dB, p.radar.NF_dB, m1.Gp_dB, perf.loss_dB));
legend('Location', 'northeast');
ylim([0 70]);

% 2. dynamic range at the ADC, per complex sample, relative to the thermal noise
nexttile;
lsb = 2*hw.adc_fs / 2^hw.adc_bits;
lev = [10*log10(2*hw.adc_fs^2), ...                    % ADC clip (both components at full scale)
       20*log10(hw.leak), ...                            % direct leakage
       util.db(hw.snr_const * util.undb(p.env.ground.discrete_rcs_dB(2)) / 150^4), ...
       0, ...                                            % thermal noise
       util.db(2 * lsb^2 / 12), ...                      % quantization noise
       util.db(hw.snr_const * 0.02 / 700^4), ...         % drone at 700 m, one sample
       util.db(hw.snr_const * 0.02 / 700^4) + m1.Gp_dB];  % ... after compression and Doppler
lab = {'ADC full scale', 'TX leakage', '30 dBsm building at 150 m', 'thermal noise', ...
    sprintf('quantization (%d bit)', hw.adc_bits), 'drone at 700 m, per sample', '... after processing'};
b = barh(lev, 'FaceColor', 'flat');
b.CData = [0.5 0.5 0.5; 0.85 0.33 0.1; 0.6 0.45 0.2; 0.2 0.2 0.2; 0.45 0.45 0.45; 0 0.45 0.74; 0 0.6 0.3];
set(gca, 'YTickLabel', lab, 'YDir', 'reverse');
grid on;
xlabel('Power per complex sample relative to thermal noise (dB)');
title(sprintf('Dynamic range: full scale %g dB over the noise, noise %.2f LSB rms', ...
    p.radar.adc_headroom_dB, sqrt(0.5)/lsb));
for k = 1:numel(lev)
    text(lev(k), k, sprintf('  %.0f dB', lev(k)), 'VerticalAlignment', 'middle');
end
xlim([min(lev) - 15, max(lev) + 25]);

% 3. range response, at 8x oversampling (continuous) and at the radio's sample rate
nexttile;
h8 = hw;
h8.fs = 8 * wf.B;
h8.dR = hw.c / (2 * h8.fs);
m8 = p.waveform.modes.search;
m8.rx_window = [];
w8 = waveform.design(m8, h8, 'x');
r8 = abs(conv(w8.tx, conj(fliplr(w8.ref))));
x8 = ((0:numel(r8)-1) - (w8.num_tx-1)) * h8.dR;
r1 = abs(conv(wf.tx, conj(fliplr(wf.ref))));
x1 = ((0:numel(r1)-1) - (wf.num_tx-1)) * hw.dR;
plot(x8, util.db((r8 / max(r8)).^2), 'LineWidth', 1.2, 'DisplayName', 'continuous (8x oversampled)');
hold on;
stem(x1, util.db((r1 / max(r1)).^2), 'filled', 'MarkerSize', 3, 'BaseValue', -80, ...
    'DisplayName', sprintf('%.0f MS/s samples (%.1f m)', hw.fs/1e6, hw.dR));
grid on;
xlim([-60 60]);
ylim([-80 3]);
xlabel('Range offset (m)');
ylabel('Matched filter output (dB)');
title(sprintf('Range: %.0f MHz LFM, %.0f us, Hamming on receive: %.1f m resolution, PSL %.0f dB', ...
    wf.B/1e6, wf.tau*1e6, wf.range_res, util.db(wf.psl)));
legend('Location', 'southoutside', 'Orientation', 'horizontal');

% 4. Doppler after the canceler: a walker against calm and windy foliage, through the same
%    canceler, Hamming window and FFT as the processor (Monte Carlo clutter, Gaussian spectrum)
nexttile;
% clutter-to-walker ratio in the walker's range bin after pulse compression: constant-gamma
% ground clutter and a 0.5 m^2 walker, both at 400 m
gnd = scene.ground.setup(p.env, hw, p.sched.search_sector);
cnr = scene.ground.cnrCompressed(gnd, hw, wf);
Rw = 400;
csr_dB = util.db(cnr(round(Rw / wf.dR) + 1) / (hw.snr_const * 0.5 / Rw^4 * wf.pc_gain));
M = wf.M;
w = util.hammingWindow(M);
dop = @(y) fftshift(abs(fft(sigproc.mtiFilter(y, p.proc.mti) .* w, M, 1)).^2, 1);
walker = dop(exp(2j*pi * (2*1.4/hw.lambda) * (0:M-1)' / wf.PRF));
ref = max(walker);
fd = ifftshift((-floor(M/2):ceil(M/2)-1)') * wf.PRF / M;
rng(1);
hold on;
for s = [p.env.ground.spread_mps, 0.6]
    sig_f = 2 * s / hw.lambda;
    H = exp(-fd.^2 / (4*sig_f^2));
    H = H / sqrt(mean(H.^2));
    S = zeros(M, 1);
    for r = 1:200
        S = S + dop(ifft(fft(util.complexNoise(M, 1)) .* H) * sqrt(util.undb(csr_dB)));
    end
    wind = 'windy';
    if s < 0.5
        wind = 'calm';
    end
    plot(wf.vel, util.db(S / 200 / ref), 'LineWidth', 1.3, ...
        'DisplayName', sprintf('foliage %.1f m/s rms (%s)', s, wind));
end
plot(wf.vel, util.db(walker / ref + 1e-12), 'k', 'LineWidth', 1.3, 'DisplayName', 'walker 0.5 m^2 at 1.4 m/s');
xline([-1 1] * p.proc.notch_v, ':', 'HandleVisibility', 'off');
grid on;
xlim([-4 4]);
ylim([-60 25]);
xlabel('Closing velocity (m/s)');
ylabel('Doppler bin power over the walker (dB)');
title(sprintf('Doppler after the canceler, %d pulses (%.2f m/s bins), walker and clutter at %d m', ...
    M, wf.v_res, Rw));
legend('Location', 'southoutside', 'NumColumns', 3);

fprintf('\nClutter over a 0.5 m^2 walker at %d m after compression: %.1f dB\n', Rw, csr_dB);
fprintf('Dynamic range per complex sample over thermal noise: full scale %.0f dB, leakage %.0f dB,\n', lev(1), lev(2));
fprintf('  quantization %.1f dB -> %.1f dB SNR loss from the ADC\n', lev(5), util.db(1 + util.undb(lev(5))));
fprintf('Raw data: %.0f MB/s at the ADC (2 channels, int16 I/Q), %.1f MB/s after the %.1f km receive gate,\n', ...
    2*4*hw.fs/1e6, 2*4*hw.fs/1e6 * wf.num_samples / round(wf.PRI*hw.fs), wf.R_max/1e3);
fprintf('  %.2f MB per dwell cube; %d range x %d Doppler cells per map\n', 2*4*wf.M*wf.num_samples/1e6, ...
    wf.num_samples, wf.M);

if save_png
    exportgraphics(f, fullfile(root, 'docs', 'img', 'campus_design.png'), 'Resolution', 100);
end
