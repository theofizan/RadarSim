%% CFAR false alarm rate check
% Target-free dwells through every CFAR type, in noise and in sea state 4 clutter. The design
% Pfa holds in noise; in spiky K-distributed clutter cell averaging lets far more through on
% the clutter ridge, and the ordered statistic CFAR holds up best.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

for ss = {[], 4}
    res = runScenario('sea_clutter', 'env.sea_state', ss{1}, 'sim.duration', 0.1, ...
        'sim.pfa_test_dwells', 150, 'sim.live_plot', false, 'sim.make_plots', false, ...
        'sim.verbose', false, 'sim.clutter_diag', false);
    pf = res.pfa;
    fprintf('\nSea state %s, %d dwells, design Pfa %.0e\n', mat2str(ss{1}), 150, pf.design);
    fprintf('  %-5s  %10s  %14s  %12s\n', 'CFAR', 'Pfa all', 'Pfa clutter', 'alpha (dB)');
    for k = 1:numel(pf.types)
        fprintf('  %-5s  %10.2e  %14.2e  %12.1f\n', pf.types{k}, pf.overall(k), pf.clutter(k), pf.alpha_dB(k));
    end
end
