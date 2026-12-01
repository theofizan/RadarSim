close all; clear; clc;

%% Jamming Sweep
% Runs radar_sim.m with no jamming, a self screening jammer (SSJ on target 2) and a
% stand-off jammer (SOJ at 45 km, 0 deg) over J/N, then the ECCM options (frequency agility,
% sidelobe canceller, home-on-jam) and one SSJ case in sea state 3 clutter. Reports track
% coverage and search Pd per target, noise floor rise, burn-through range, the jam strobe
% bearing error and the home-on-jam angle track.

jw.dir = fileparts(mfilename('fullpath'));
jw.base = struct('sim_time', 10, 'live_plot', false, 'make_plots', false, ...
    'sea_state', [], 'clutter_diag', false, 'cfar_type', 'CA');
jam0 = struct('on', true, 'type', 'SSJ', 'target', 2, 'pos', [0; 45e3], 'JNR_dB', 40, 'Bj', 5e6, 'fj', 0);

% name, jammer type ('' = off), J/N (dB), agile channels, sea state, SLC, HOJ
jw.cases = {
    'No jamming',            '',    0,  1, [], false, false
    'SSJ 20 dB',             'SSJ', 20, 1, [], false, false
    'SSJ 30 dB',             'SSJ', 30, 1, [], false, false
    'SSJ 40 dB',             'SSJ', 40, 1, [], false, false
    'SSJ 50 dB',             'SSJ', 50, 1, [], false, false
    'SOJ 40 dB',             'SOJ', 40, 1, [], false, false
    'SOJ 50 dB',             'SOJ', 50, 1, [], false, false
    'SOJ 60 dB',             'SOJ', 60, 1, [], false, false
    'SSJ 40 dB + agile x8',  'SSJ', 40, 8, [], false, false
    'SOJ 60 dB + agile x8',  'SOJ', 60, 8, [], false, false
    'SSJ 40 dB + SS 3',      'SSJ', 40, 1, 3,  false, false
    'SOJ 60 dB + SLC',       'SOJ', 60, 1, [], true,  false
    'SSJ 50 dB + SLC',       'SSJ', 50, 1, [], true,  false
    'SSJ 40 dB + HOJ',       'SSJ', 40, 1, [], false, true
    'SOJ 60 dB + HOJ',       'SOJ', 60, 1, [], false, true
    'SSJ 50 dB + all three', 'SSJ', 50, 8, [], true,  true
};
jw.save_figs = true;

nc = size(jw.cases, 1);
jw.res = cell(1, nc);
for jw_i = 1:nc
    cfg = jw.base;
    cfg.jam = jam0;
    cfg.jam.on = ~isempty(jw.cases{jw_i,2});
    if cfg.jam.on
        cfg.jam.type = jw.cases{jw_i,2};
    end
    cfg.jam.JNR_dB = jw.cases{jw_i,3};
    cfg.agile_channels = jw.cases{jw_i,4};
    cfg.sea_state = jw.cases{jw_i,5};
    cfg.slc = jw.cases{jw_i,6};
    cfg.hoj = jw.cases{jw_i,7};
    fprintf('\n========== %s ==========\n', jw.cases{jw_i,1});
    run(fullfile(jw.dir, 'radar_sim.m'));
    jw.res{jw_i} = out;
    clearvars -except jw jw_i jam0 nc
end

%% Summary table
nt = numel(jw.res{1}.coverage);
fprintf('\n\n===== Jamming sweep, %.0f s each, CA-CFAR (jammer on T2 for SSJ, at 45 km / 0 deg for SOJ) =====\n', ...
    jw.base.sim_time);
fprintf('%-22s %9s %9s %9s %9s  ', 'Case', 'rise(dB)', 'max(dB)', 'R_bt(km)', 'strobe');
fprintf('  cov T%d', 1:nt);
fprintf('   Pd T2  false/dwell  HOJ rms(deg)  HOJ held(%%)\n');
for i = 1:nc
    r = jw.res{i};
    fprintf('%-22s %9.1f %9.1f %9.1f %9.1f  ', jw.cases{i,1}, r.jam_rise_mean, r.jam_rise_max, r.R_bt/1e3, r.strobe_err);
    fprintf('  %6.0f', r.coverage);
    fprintf('   %5.2f  %8.2f  %11.2f  %11.0f\n', r.pd(2), r.false_dets_per_dwell, r.hoj_rms, r.hoj_held);
end

%% Plots
figs = gobjects(0);
tn = arrayfun(@(k) sprintf('T%d', k), 1:nt, 'UniformOutput', false);
covs = cell2mat(cellfun(@(r) r.coverage(:)', jw.res, 'UniformOutput', false)');
ssj = [1 2 3 4 5];
soj = [1 6 7 8];
jnr_ssj = [0 20 30 40 50];
jnr_soj = [0 40 50 60];

figs(end+1) = figure('Position', [50 50 1200 450]);
subplot(1, 2, 1);
plot(jnr_ssj, covs(ssj,:), 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', jnr_ssj, 'XTickLabel', {'off', '20', '30', '40', '50'});
ylim([0 105]);
xlabel('J/N at 20 km (dB)');
ylabel('Track Coverage (%)');
title('Self Screening Jammer on T2');
legend(tn, 'Location', 'southwest');
subplot(1, 2, 2);
plot(jnr_soj, covs(soj,:), 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', jnr_soj, 'XTickLabel', {'off', '40', '50', '60'});
ylim([0 105]);
xlabel('J/N at 20 km (dB)');
ylabel('Track Coverage (%)');
title('Stand-off Jammer at 45 km, 0 deg');
legend(tn, 'Location', 'southwest');

figs(end+1) = figure('Position', [50 50 1200 450]);
show = [4 9 8 10];
for j = 1:numel(show)
    ls = jw.res{show(j)}.last_scan;
    plot(ls(:,1), ls(:,2), 'o-', 'LineWidth', 1.5, 'DisplayName', jw.cases{show(j),1});
    hold on;
end
grid on;
xlabel('Beam Azimuth (deg)');
ylabel('Noise Floor Rise (dB)');
title('Jamming vs Beam, Last Scan (strobe at the jammer bearing)');
legend('show');

% ECCM comparison: track coverage per target with each protection
figs(end+1) = figure('Position', [50 50 1300 450]);
groups = {[4 9 14], [8 10 12 15], [5 13 16]};
gtitles = {'SSJ 40 dB on T2', 'SOJ 60 dB at 45 km', 'SSJ 50 dB on T2'};
for g = 1:numel(groups)
    subplot(1, 3, g);
    bar(covs(groups{g},:)');
    grid on;
    set(gca, 'XTickLabel', tn);
    ylim([0 105]);
    ylabel('Track Coverage (%)');
    title(gtitles{g});
    legend(jw.cases(groups{g},1), 'Location', 'southoutside');
end
sgtitle('ECCM: Frequency Agility, Sidelobe Canceller, Home-on-Jam');

% home-on-jam bearing track vs truth
figs(end+1) = figure('Position', [50 50 900 450]);
for i = [14 15 16]
    h = jw.res{i}.hoj_log;
    if ~isempty(h)
        plot(h(:,1), h(:,2) - h(:,3), '.-', 'DisplayName', jw.cases{i,1});
        hold on;
    end
end
grid on;
xlabel('Time (s)');
ylabel('Bearing Error (deg)');
title('Home-on-Jam Angle Track Error vs Truth');
legend('show');

if jw.save_figs
    out_dir = fullfile(jw.dir, 'jam_results');
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end
    names = {'coverage_vs_jnr', 'jam_strobes', 'eccm_coverage', 'hoj_error'};
    for k = 1:numel(figs)
        exportgraphics(figs(k), fullfile(out_dir, [names{k} '.png']), 'Resolution', 110);
    end
    save(fullfile(out_dir, 'jam_sweep.mat'), 'jw');
    fprintf('\nFigures and results saved to %s\n', out_dir);
end
