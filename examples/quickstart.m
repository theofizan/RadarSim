%% Quick start
% Run from anywhere. Walks through listing, previewing, running and changing a scenario.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

%% 1. What scenarios are there?
scenarios.list();

%% 2. Look at one before running it
viz.scenario('crossing');

%% 3. Run it (live PPI, then result figures)
res = runScenario('crossing');

%% 4. Change parameters without editing any file: dotted paths into config.defaults
res_os = runScenario('crossing', 'proc.cfar.type', 'OS', 'track.q', 8, 'sim.live_plot', false);

%% 5. Every parameter and its default
p = config.defaults();
disp(p.radar);
