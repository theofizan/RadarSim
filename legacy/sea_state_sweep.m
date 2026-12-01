close all; clear; clc;

%% Sea State Sweep
% Runs radar_sim.m with no clutter and for Douglas sea states 0-6, then compares
% search Pd and track coverage per target, false alarms, empirical Pfa per CFAR type
% (no-target dwells), clutter-to-noise vs range, amplitude statistics and range-Doppler maps.
% Every option in radar_sim.m can be set through sw.base.

sw.dir = fileparts(mfilename('fullpath'));
sw.states = {[], 0, 1, 2, 3, 4, 5, 6}; % [] = thermal noise only
sw.base = struct('sim_time', 10, 'live_plot', false, 'make_plots', false, ...
    'radar_height', 20, 'pol', 'HH', 'sigma0_model', 'NRL', 'wind_az', 0, 'multipath', false, ...
    'mti', 'none', 'notch_v', 0, 'cfar_type', 'CA', ...
    'pfa_test_dwells', 200, 'pfa_test_cfar', {{'CA', 'GOCA', 'SOCA', 'OS'}}, 'diag_az', 15);
% default targets plus a slow 10 m^2 boat at 7 km inside the clutter
% range (m), azimuth (deg), vx (m/s), vy (m/s), RCS (m^2), altitude (m)
sw.base.tgt_list = [
    14e3  -20   26     -75     2    500
    18e3   10  100       0     3   1000
    25e3   30   20      35     5   3000
     9e3  -35   30      40     0.5  100
    22e3   -5   10    -110     1    300
     7e3   15   -2.07   -7.73 10      3
];
sw.save_figs = true;

sw.res = cell(1, numel(sw.states));
for sw_i = 1:numel(sw.states)
    cfg = sw.base;
    cfg.sea_state = sw.states{sw_i};
    fprintf('\n========== Sea state %s ==========\n', mat2str(cfg.sea_state));
    run(fullfile(sw.dir, 'radar_sim.m'));
    sw.res{sw_i} = out;
    clearvars -except sw sw_i
end

%% Summary table
ns = numel(sw.states);
nt = size(sw.base.tgt_list, 1);
types = sw.base.pfa_test_cfar;
ss_x = cellfun(@(s) ifelse_(isempty(s), -1, s), sw.states);
ss_lbl = cellfun(@(s) ifelse_(isempty(s), 'none', sprintf('%d', s)), sw.states, 'UniformOutput', false);
pd = zeros(ns, nt); covg = pd; pfa_all = zeros(ns, numel(types)); pfa_clut = pfa_all;
fdet = zeros(ns, 1); ftrk = fdet; s0_5 = nan(ns, 1); cnr_5 = s0_5; nu_5 = s0_5;
for i = 1:ns
    r = sw.res{i};
    pd(i,:) = r.pd;
    covg(i,:) = r.coverage;
    fdet(i) = r.false_dets_per_dwell;
    ftrk(i) = r.false_conf_tracks;
    pfa_all(i,:) = r.pfa.overall';
    pfa_clut(i,:) = r.pfa.clutter';
    if ~isempty(r.diag)
        k = find(r.diag.prof(:,1) == 5e3);
        s0_5(i) = r.diag.prof(k,3);
        nu_5(i) = r.diag.prof(k,4);
        cnr_5(i) = r.diag.prof(k,5);
    end
end

fprintf('\n\n===== Sea state sweep: %s, %s, radar height %.0f m, tracking CFAR %s, MTI %s, %.0f s each =====\n', ...
    sw.base.pol, sw.base.sigma0_model, sw.base.radar_height, sw.base.cfar_type, sw.base.mti, sw.base.sim_time);
fprintf('At 5 km:  SS   sigma0(dB)  CNR(dB)  K shape\n');
for i = 1:ns
    fprintf('        %4s   %8.1f  %7.1f  %7.2f\n', ss_lbl{i}, s0_5(i), cnr_5(i), nu_5(i));
end
fprintf('\nSearch Pd per target (T6 = boat in clutter)\n   SS ');
fprintf('    T%d', 1:nt);
fprintf('   false det/dwell  false conf tracks\n');
for i = 1:ns
    fprintf(' %4s ', ss_lbl{i});
    fprintf('  %4.2f', pd(i,:));
    fprintf('   %10.2f  %12d\n', fdet(i), ftrk(i));
end
fprintf('\nTrack coverage per target (%%)\n   SS ');
fprintf('    T%d', 1:nt);
fprintf('\n');
for i = 1:ns
    fprintf(' %4s ', ss_lbl{i});
    fprintf('  %4.0f', covg(i,:));
    fprintf('\n');
end
fprintf('\nEmpirical Pfa, %d no-target dwells per sea state (design %.0e)\n   SS ', ...
    sw.base.pfa_test_dwells, 1e-6);
fprintf('  %9s', types{:});
fprintf('   |  clutter ridge:');
fprintf('  %9s', types{:});
fprintf('\n');
for i = 1:ns
    fprintf(' %4s ', ss_lbl{i});
    fprintf('  %9.2e', pfa_all(i,:));
    fprintf('   |                ');
    fprintf('  %9.2e', pfa_clut(i,:));
    fprintf('\n');
end

%% Plots
cl = lines(ns);
has = find(cellfun(@(r) ~isempty(r.diag), sw.res));
figs = gobjects(0);

% clutter-to-noise vs range
figs(end+1) = figure('Position', [50 50 900 550]);
hold on;
for i = has
    d = sw.res{i}.diag;
    plot(d.R/1e3, 10*log10(d.cnr_ana), 'Color', cl(i,:), 'LineWidth', 1.5, 'DisplayName', ['SS ' ss_lbl{i}]);
end
for i = has
    d = sw.res{i}.diag;
    plot(d.R(1:10:end)/1e3, 10*log10(d.cnr_emp(1:10:end)), '.', 'Color', cl(i,:), 'HandleVisibility', 'off');
end
grid on;
xlim([3 sw.res{has(1)}.diag.R(end)/1e3]);
ylim([-40 60]);
xlabel('Range (km)');
ylabel('CNR (dB)');
title(sprintf('Clutter-to-Noise per Pulse after Pulse Compression (%s, h = %.0f m; lines model, dots simulated)', ...
    sw.base.pol, sw.base.radar_height));
legend('show');

% amplitude statistics
figs(end+1) = figure('Position', [50 50 1500 750]);
for j = 1:numel(has)
    i = has(j);
    d = sw.res{i}.diag;
    subplot(2, 4, j);
    semilogy(d.z, d.z_pdf_cell, 'k.', d.z, d.z_pdf, 'mo', 'MarkerSize', 4);
    hold on;
    semilogy(d.z, d.pdf_ray, 'b-', d.z, d.pdf_k_model, 'r-', d.z, d.pdf_k_fit, 'm--');
    grid on;
    ylim([1e-5 2]);
    xlim([0 min(d.z(end), 10)]);
    xlabel('Amplitude / rms');
    ylabel('PDF');
    title(sprintf('SS %s, %.1f-%.1f km', ss_lbl{i}, d.z_window/1e3));
    legend('Cell', 'After PC', 'Rayleigh', sprintf('K \\nu=%.2f model', d.nu_model), ...
        sprintf('K \\nu=%.2f fit PC', d.nu_fit), 'FontSize', 7);
end
sgtitle('Clutter Amplitude: Simulated vs Rayleigh and K');

% range-Doppler maps
figs(end+1) = figure('Position', [50 50 1500 750]);
for j = 1:numel(has)
    i = has(j);
    d = sw.res{i}.diag;
    subplot(2, 4, j);
    imagesc(d.rd_vel, d.R/1e3, d.rd);
    axis xy;
    clim([0 60]);
    ylim([3 20]);
    colorbar;
    xlabel('Closing Velocity (m/s)');
    ylabel('Range (km)');
    title(sprintf('SS %s, beam %.0f deg', ss_lbl{i}, d.rd_az));
end
sgtitle('Range-Doppler Maps with Clutter (dB above thermal noise)');

% empirical Pfa vs sea state
figs(end+1) = figure('Position', [50 50 1200 450]);
for p = 1:2
    subplot(1, 2, p);
    if p == 1
        y = pfa_all; ttl = 'Empirical Pfa, All Tested Cells';
    else
        y = pfa_clut; ttl = 'Empirical Pfa, Clutter Ridge Cells';
    end
    y(y == 0) = NaN;
    semilogy(ss_x, y, 'o-', 'LineWidth', 1.5);
    hold on;
    semilogy(ss_x([1 end]), [1e-6 1e-6], 'k--');
    grid on;
    set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
    xlabel('Sea State');
    ylabel('P_{fa}');
    title(ttl);
    legend([types, {'Design'}], 'Location', 'northwest');
end

% Pd, coverage, false alarms vs sea state
figs(end+1) = figure('Position', [50 50 1500 450]);
tn = arrayfun(@(k) sprintf('T%d', k), 1:nt, 'UniformOutput', false);
subplot(1, 3, 1);
plot(ss_x, pd, 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
ylim([0 1.05]);
xlabel('Sea State');
ylabel('Search P_d');
title('Search Pd per Target');
legend(tn, 'Location', 'southwest');
subplot(1, 3, 2);
plot(ss_x, covg, 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
ylim([0 105]);
xlabel('Sea State');
ylabel('Coverage (%)');
title('Track Coverage per Target');
legend(tn, 'Location', 'southwest');
subplot(1, 3, 3);
yyaxis left;
semilogy(ss_x, max(fdet, 1e-3), 'o-', 'LineWidth', 1.5);
ylabel('False Detections per Search Dwell');
yyaxis right;
plot(ss_x, ftrk, 's-', 'LineWidth', 1.5);
ylabel('Confirmed False Tracks');
grid on;
set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
xlabel('Sea State');
title(sprintf('False Alarms (%s CFAR)', sw.base.cfar_type));

if sw.save_figs
    out_dir = fullfile(sw.dir, 'sweep_results');
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end
    names = {'cnr_vs_range', 'amplitude_pdf', 'range_doppler', 'pfa_vs_sea_state', 'pd_coverage'};
    for k = 1:numel(figs)
        exportgraphics(figs(k), fullfile(out_dir, [names{k} '.png']), 'Resolution', 110);
    end
    save(fullfile(out_dir, 'sweep.mat'), 'sw');
    fprintf('\nFigures and results saved to %s\n', out_dir);
end

function v = ifelse_(c, a, b)
    if c
        v = a;
    else
        v = b;
    end
end
