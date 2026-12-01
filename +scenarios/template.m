function scn = template()
%TEMPLATE Annotated starting point for a new scenario. Copy this file within +scenarios,
%   rename it (file name = scenario name) and edit. Run it with runScenario('yourname').
%
%   Geometry: radar at the origin, x east, y north, azimuth in degrees from +y toward +x.
%   The default search sector is -45..45 deg and the default waveforms (PRF 5 kHz) have a
%   30 km unambiguous range with a 3 km blind zone; the setup printout gives exact numbers.
%   viz.scenario('template') draws the geometry without running anything.

scn.name = 'template';
scn.description = 'Annotated example: three targets with different motion models, no clutter.';

% ---- targets: any mix of position and motion styles (help scene.target)
scn.targets = [
    % range/azimuth start, constant velocity
    scene.target('name', 'Inbound', 'range', 14e3, 'az', -10, 'speed', 150, 'heading', 170, 'rcs', 2)
    % x/y start, velocity vector, fluctuating RCS
    scene.target('name', 'Crosser', 'pos', [-6e3 9e3], 'vel', [120 0], 'rcs', 1, 'swerling', 1)
    % timed waypoints: a dogleg (t x y)
    scene.target('name', 'Dogleg', 'waypoints', [0 5e3 12e3; 6 5e3 10e3; 15 7e3 9e3], 'rcs', 3)
];

% ---- jammers (help scene.jammer), none here
% scn.jammers = scene.jammer('type', 'SSJ', 'host', 'Inbound', 'jnr_dB', 30);

% ---- parameter overrides: any field of config.defaults, nested the same way
scn.params.sim.duration = 15;
scn.params.env.sea_state = [];          % no sea clutter
scn.params.proc.cfar.type = 'CA';
% a different waveform for track dwells:
% scn.params.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, 'PRF', 4.5e3, 'pulses', 32);
end
