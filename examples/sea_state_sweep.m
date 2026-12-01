%% Sea State Sweep
% Runs the sea_clutter scenario with no clutter and for Douglas sea states 0-6, then compares
% search Pd and track coverage per target, false alarms, the empirical Pfa of each CFAR type
% (target-free dwells), clutter-to-noise vs range, amplitude statistics and range-Doppler maps.
% Any parameter can be changed for every run through 'base' (dotted path, value pairs).
% The processing is set to the plain one of the original simulator (2D CA-CFAR window, no
% MTI) to show what the clutter does to it; the sea_clutter scenario's own processing
% (range-only OS-CFAR + 3-pulse MTI) can be swept by deleting the 'proc.*' entries.
close all; clear; clc;
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

states = {[], 0, 1, 2, 3, 4, 5, 6};   % [] = receiver noise only
base = {'sim.duration', 10, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false, ...
    'sim.clutter_diag', true, 'sim.pfa_test_dwells', 200, ...
    'proc.cfar.type', 'CA', 'proc.cfar.guard', [2 1], 'proc.cfar.ref', [8 2], 'proc.mti', 'none'};
save_figs = true;

ns = numel(states);
res = cell(1, ns);
for i = 1:ns
    fprintf('Sea state %-4s ... ', mat2str(states{i}));
    res{i} = runScenario('sea_clutter', base{:}, 'env.sea_state', states{i});
    fprintf('done (%.0f s)\n', res{i}.runtime);
end

%% Summary table
p = res{1}.p;
names = res{1}.target_names;
nt = numel(names);
types = p.sim.pfa_test_cfar;
ss_x = cellfun(@(s) ifelse(isempty(s), -1, s), states);
ss_lbl = cellfun(@(s) ifelse(isempty(s), 'none', sprintf('%d', s)), states, 'UniformOutput', false);
pd = zeros(ns, nt); covg = pd; pfa_all = zeros(ns, numel(types)); pfa_clut = pfa_all;
fdet = zeros(ns, 1); ftrk = fdet; s0_5 = nan(ns, 1); cnr_5 = s0_5; nu_5 = s0_5;
for i = 1:ns
    r = res{i};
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

fprintf('\n===== Sea state sweep: %s, %s, radar height %.0f m, tracking CFAR %s, MTI %s, %.0f s each =====\n', ...
    p.radar.pol, p.env.sigma0_model, p.radar.height, p.proc.cfar.type, p.proc.mti, p.sim.duration);
fprintf('At 5 km:  SS   sigma0(dB)  CNR(dB)  K shape\n');
for i = 1:ns
    fprintf('        %4s   %8.1f  %7.1f  %7.2f\n', ss_lbl{i}, s0_5(i), cnr_5(i), nu_5(i));
end
fprintf('\nSearch Pd per target\n   SS ');
fprintf('  %6s', names{:});
fprintf('   false det/dwell  false conf tracks\n');
for i = 1:ns
    fprintf(' %4s ', ss_lbl{i});
    fprintf('  %6.2f', pd(i,:));
    fprintf('   %10.2f  %12d\n', fdet(i), ftrk(i));
end
fprintf('\nTrack coverage per target (%%)\n   SS ');
fprintf('  %6s', names{:});
fprintf('\n');
for i = 1:ns
    fprintf(' %4s ', ss_lbl{i});
    fprintf('  %6.0f', covg(i,:));
    fprintf('\n');
end
fprintf('\nEmpirical Pfa, %d target-free dwells per sea state (design %.0e)\n   SS ', ...
    p.sim.pfa_test_dwells, p.proc.cfar.pfa);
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
has = find(cellfun(@(r) ~isempty(r.diag), res));
figs = gobjects(0);

figs(end+1) = figure('Position', [50 50 900 550]);
hold on;
for i = has
    d = res{i}.diag;
    plot(d.R/1e3, util.db(d.cnr_ana), 'Color', cl(i,:), 'LineWidth', 1.5, 'DisplayName', ['SS ' ss_lbl{i}]);
end
for i = has
    d = res{i}.diag;
    plot(d.R(1:10:end)/1e3, util.db(d.cnr_emp(1:10:end)), '.', 'Color', cl(i,:), 'HandleVisibility', 'off');
end
grid on;
xlim([3 res{has(1)}.diag.R(end)/1e3]);
ylim([-40 60]);
xlabel('Range (km)');
ylabel('CNR (dB)');
title(sprintf('Clutter-to-Noise per Pulse after Pulse Compression (%s, h = %.0f m; lines model, dots simulated)', ...
    p.radar.pol, p.radar.height));
legend('show');

figs(end+1) = figure('Position', [50 50 1500 750]);
for j = 1:numel(has)
    d = res{has(j)}.diag;
    subplot(2, 4, j);
    semilogy(d.z, d.z_pdf_cell, 'k.', d.z, d.z_pdf, 'mo', 'MarkerSize', 4);
    hold on;
    semilogy(d.z, d.pdf_ray, 'b-', d.z, d.pdf_k_model, 'r-', d.z, d.pdf_k_fit, 'm--');
    grid on;
    ylim([1e-5 2]);
    xlim([0 min(d.z(end), 10)]);
    xlabel('Amplitude / rms');
    ylabel('PDF');
    title(sprintf('SS %s, %.1f-%.1f km', ss_lbl{has(j)}, d.z_window/1e3));
    legend('Cell', 'After PC', 'Rayleigh', sprintf('K \\nu=%.2f model', d.nu_model), ...
        sprintf('K \\nu=%.2f fit PC', d.nu_fit), 'FontSize', 7);
end
sgtitle('Clutter Amplitude: Simulated vs Rayleigh and K');

figs(end+1) = figure('Position', [50 50 1500 750]);
for j = 1:numel(has)
    d = res{has(j)}.diag;
    subplot(2, 4, j);
    imagesc(d.rd_vel, d.R/1e3, d.rd);
    axis xy;
    clim([0 60]);
    ylim([3 20]);
    colorbar;
    xlabel('Closing Velocity (m/s)');
    ylabel('Range (km)');
    title(sprintf('SS %s, beam %.0f deg', ss_lbl{has(j)}, d.rd_az));
end
sgtitle('Range-Doppler Maps with Clutter (dB above thermal noise)');

figs(end+1) = figure('Position', [50 50 1200 450]);
for k = 1:2
    subplot(1, 2, k);
    if k == 1
        y = pfa_all; ttl = 'Empirical Pfa, All Tested Cells';
    else
        y = pfa_clut; ttl = 'Empirical Pfa, Clutter Ridge Cells';
    end
    y(y == 0) = NaN;
    semilogy(ss_x, y, 'o-', 'LineWidth', 1.5);
    hold on;
    semilogy(ss_x([1 end]), p.proc.cfar.pfa*[1 1], 'k--');
    grid on;
    set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
    xlabel('Sea State');
    ylabel('P_{fa}');
    title(ttl);
    legend([types, {'Design'}], 'Location', 'northwest');
end

figs(end+1) = figure('Position', [50 50 1500 450]);
subplot(1, 3, 1);
plot(ss_x, pd, 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
ylim([0 1.05]);
xlabel('Sea State');
ylabel('Search P_d');
title('Search Pd per Target');
legend(names, 'Location', 'southwest');
subplot(1, 3, 2);
plot(ss_x, covg, 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', ss_x, 'XTickLabel', ss_lbl);
ylim([0 105]);
xlabel('Sea State');
ylabel('Coverage (%)');
title('Track Coverage per Target');
legend(names, 'Location', 'southwest');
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
title(sprintf('False Alarms (%s CFAR)', p.proc.cfar.type));

if save_figs
    out_dir = fullfile(root, 'results', 'sea_state_sweep');
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end
    fn = {'cnr_vs_range', 'amplitude_pdf', 'range_doppler', 'pfa_vs_sea_state', 'pd_coverage'};
    for k = 1:numel(figs)
        exportgraphics(figs(k), fullfile(out_dir, [fn{k} '.png']), 'Resolution', 110);
    end
    save(fullfile(out_dir, 'sweep.mat'), 'res', 'states');
    fprintf('\nFigures and results saved to %s\n', out_dir);
end

function v = ifelse(c, a, b)
    if c
        v = a;
    else
        v = b;
    end
end
