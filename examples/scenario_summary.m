%% Run every scenario headless and print one summary table
% A quick regression check after changing the radar: targets held, coverage, false tracks
% and false detections per scenario.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

list = scenarios.list();
names = list.Name(~strcmp(list.Name, 'template'));
n = numel(names);
[held, total, false_trk, runtime, sim_t] = deal(zeros(n, 1));
[min_cov, fdet] = deal(zeros(n, 1));
notes = cell(n, 1);
for k = 1:n
    fprintf('%-12s ... ', names{k});
    r = runScenario(names{k}, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false, ...
        'sim.clutter_diag', false);
    held(k) = sum(r.coverage >= 90);
    total(k) = numel(r.coverage);
    min_cov(k) = min(r.coverage);
    false_trk(k) = r.false_conf_tracks;
    fdet(k) = r.false_dets_per_dwell;
    runtime(k) = r.runtime;
    sim_t(k) = r.sim_time;
    nt = {};
    if isfinite(r.R_bt)
        nt{end+1} = sprintf('burn-through %.1f km', r.R_bt/1e3); %#ok<SAGROW>
    end
    if ~isempty(r.hoj_log)
        nt{end+1} = sprintf('HOJ bearing RMS %.2f deg', r.hoj_rms); %#ok<SAGROW>
    end
    notes{k} = strjoin(nt, ', ');
    fprintf('done (%.0f s)\n', r.runtime);
end
T = table(names, held, total, min_cov, false_trk, fdet, sim_t, runtime, notes, 'VariableNames', ...
    {'Scenario', 'Held', 'Targets', 'MinCoverage', 'FalseTracks', 'FalseDetPerDwell', 'SimTime_s', ...
    'RunTime_s', 'Notes'});
disp(T);
