%% Custom scenario without a file
% A scenario is a plain struct, so it can be built in a script. To keep one, put the same
% code in a function under +scenarios (see +scenarios/template.m).
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

scn.name = 'harbour_patrol';
scn.description = 'Two patrol boats and a helicopter near a coastline, sea state 2, VV.';

% geometry in metres: x east, y north, radar at the origin looking north
scn.targets = [
    scene.target('name', 'Boat1', 'path', [-4e3 6e3; 2e3 6e3; 2e3 9e3], 'speed', 15, 'rcs', 20, 'alt', 4)
    scene.target('name', 'Boat2', 'range', 8e3, 'az', 30, 'speed', 12, 'heading', 270, 'rcs', 10, 'alt', 3)
    scene.target('name', 'Helo', 'pos', [0 12e3], 'vel', [40 -30], 'rcs', 4, 'alt', 300, 'swerling', 1)
];

% radar and processing changes for this scenario
scn.params.env.sea_state = 2;
scn.params.radar.pol = 'VV';
scn.params.radar.height = 30;
scn.params.proc.cfar.type = 'OS';
scn.params.proc.cfar.guard = [2 0];      % range-only CFAR window: robust on the narrow clutter ridge
scn.params.proc.cfar.ref = [12 0];
scn.params.proc.mti = '3pulse';          % cancels most of the sea clutter before the Doppler FFT
scn.params.track.filter = 'imm';         % the boat turns at the end of its path
scn.params.sched.search_sector = [-60 60];
scn.params.sched.max_track_az = 70;
scn.params.sim.duration = 20;

viz.scenario(scn);
res = runScenario(scn);
