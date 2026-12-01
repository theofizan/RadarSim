%% Jamming Sweep
% Baseline targets with no jamming, a self screening jammer (SSJ on T2) and a stand-off jammer
% (SOJ at 45 km, 0 deg) over J/N, then the ECCM options (frequency agility, sidelobe
% canceller, home-on-jam) and one SSJ case in sea state 3 clutter. Reports track coverage
% and search Pd per target, noise floor rise, burn-through range, jam strobe bearing error
% and the home-on-jam angle track.
close all; clear; clc;
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

base = {'sim.duration', 10, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false};
% name, jammer type ('' = off), J/N (dB), agile channels, sea state, SLC, HOJ
cases = {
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
save_figs = true;

nc = size(cases, 1);
res = cell(1, nc);
for i = 1:nc
    scn = scenarios.baseline();
    switch cases{i,2}
        case 'SSJ'
            scn.jammers = scene.jammer('type', 'SSJ', 'host', 'T2', 'jnr_dB', cases{i,3});
        case 'SOJ'
            scn.jammers = scene.jammer('type', 'SOJ', 'pos', [0 45e3], 'jnr_dB', cases{i,3});
    end
    fprintf('%-22s ... ', cases{i,1});
    res{i} = runScenario(scn, base{:}, 'eccm.agile_channels', cases{i,4}, 'env.sea_state', cases{i,5}, ...
        'eccm.slc', cases{i,6}, 'eccm.hoj', cases{i,7});
    fprintf('done (%.0f s)\n', res{i}.runtime);
end

%% Summary table
names = res{1}.target_names;
nt = numel(names);
fprintf('\n===== Jamming sweep, %.0f s each (SSJ on T2, SOJ at 45 km / 0 deg) =====\n', res{1}.p.sim.duration);
fprintf('%-22s %9s %9s %9s %9s  ', 'Case', 'rise(dB)', 'max(dB)', 'R_bt(km)', 'strobe');
fprintf('  cov %-3s', names{:});
fprintf('   Pd T2  false/dwell  HOJ rms(deg)  HOJ held(%%)\n');
for i = 1:nc
    r = res{i};
    fprintf('%-22s %9.1f %9.1f %9.1f %9.1f  ', cases{i,1}, r.jam_rise_mean, r.jam_rise_max, r.R_bt/1e3, r.strobe_err);
    fprintf('  %7.0f', r.coverage);
    fprintf('   %5.2f  %8.2f  %11.2f  %11.0f\n', r.pd(2), r.false_dets_per_dwell, r.hoj_rms, r.hoj_held);
end

%% Plots
figs = gobjects(0);
covs = cell2mat(cellfun(@(r) r.coverage(:)', res, 'UniformOutput', false)');
ssj = [1 2 3 4 5];
soj = [1 6 7 8];

figs(end+1) = figure('Position', [50 50 1200 450]);
subplot(1, 2, 1);
plot([0 20 30 40 50], covs(ssj,:), 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', [0 20 30 40 50], 'XTickLabel', {'off', '20', '30', '40', '50'});
ylim([0 105]);
xlabel('J/N at 20 km (dB)');
ylabel('Track Coverage (%)');
title('Self Screening Jammer on T2');
legend(names, 'Location', 'southwest');
subplot(1, 2, 2);
plot([0 40 50 60], covs(soj,:), 'o-', 'LineWidth', 1.5);
grid on;
set(gca, 'XTick', [0 40 50 60], 'XTickLabel', {'off', '40', '50', '60'});
ylim([0 105]);
xlabel('J/N at 20 km (dB)');
ylabel('Track Coverage (%)');
title('Stand-off Jammer at 45 km, 0 deg');
legend(names, 'Location', 'southwest');

figs(end+1) = figure('Position', [50 50 1200 450]);
for i = [4 9 8 10]
    ls = res{i}.last_scan;
    plot(ls(:,1), ls(:,2), 'o-', 'LineWidth', 1.5, 'DisplayName', cases{i,1});
    hold on;
end
grid on;
xlabel('Beam Azimuth (deg)');
ylabel('Noise Floor Rise (dB)');
title('Jamming vs Beam, Last Scan (strobe at the jammer bearing)');
legend('show');

figs(end+1) = figure('Position', [50 50 1300 450]);
groups = {[4 9 14], [8 10 12 15], [5 13 16]};
gtitles = {'SSJ 40 dB on T2', 'SOJ 60 dB at 45 km', 'SSJ 50 dB on T2'};
for g = 1:numel(groups)
    subplot(1, 3, g);
    bar(covs(groups{g},:)');
    grid on;
    set(gca, 'XTickLabel', names);
    ylim([0 105]);
    ylabel('Track Coverage (%)');
    title(gtitles{g});
    legend(cases(groups{g},1), 'Location', 'southoutside');
end
sgtitle('ECCM: Frequency Agility, Sidelobe Canceller, Home-on-Jam');

figs(end+1) = figure('Position', [50 50 900 450]);
for i = [14 15 16]
    h = res{i}.hoj_log;
    if ~isempty(h)
        plot(h(:,1), h(:,2) - h(:,3), '.-', 'DisplayName', cases{i,1});
        hold on;
    end
end
grid on;
xlabel('Time (s)');
ylabel('Bearing Error (deg)');
title('Home-on-Jam Angle Track Error vs Truth');
legend('show');

if save_figs
    out_dir = fullfile(root, 'results', 'jamming_sweep');
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end
    fn = {'coverage_vs_jnr', 'jam_strobes', 'eccm_coverage', 'hoj_error'};
    for k = 1:numel(figs)
        exportgraphics(figs(k), fullfile(out_dir, [fn{k} '.png']), 'Resolution', 110);
    end
    save(fullfile(out_dir, 'jam_sweep.mat'), 'res', 'cases');
    fprintf('\nFigures and results saved to %s\n', out_dir);
end
