%% Probability of detection vs SNR: simulation vs theory
% The whole chain (scene -> pulse compression -> Doppler FFT -> CA-CFAR -> peak picking and
% sidelobe blanking) on a Swerling 1 target, against the closed-form CA-CFAR Pd. Agreement
% says the processing gains, the CFAR threshold and the detection logic are all right.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
rng(2);

snr = 4:2:24;
out = metrics.pdTest(snr, 300);

figure('Name', 'Pd vs SNR');
plot(out.snr_dB, out.pd_theory, 'k-', 'LineWidth', 1.5);
hold on;
plot(out.snr_dB, out.pd, 'o', 'MarkerFaceColor', [0 0.45 0.74]);
% 95% binomial interval of the simulated points
e = 1.96 * sqrt(max(out.pd .* (1 - out.pd), 1/out.n_dwells) / out.n_dwells);
errorbar(out.snr_dB, out.pd, e, 'LineStyle', 'none', 'Color', [0 0.45 0.74]);
grid on;
xlabel('SNR in the range-Doppler cell (dB)');
ylabel('P_d');
title(sprintf('CA-CFAR, Swerling 1, P_{fa} = 10^{-6}, N = %d, \\alpha = %.1f dB', out.N, out.alpha_dB));
legend('Theory (1 + \alpha / N(1+SNR))^{-N}', sprintf('Simulated (%d dwells per point)', out.n_dwells), ...
    'Location', 'southeast');
ylim([0 1]);
fprintf('  SNR(dB)   Pd sim   Pd theory\n');
fprintf('  %6.1f   %6.3f   %6.3f\n', [out.snr_dB; out.pd; out.pd_theory]);
