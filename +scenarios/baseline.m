function scn = baseline()
%BASELINE Five air targets in receiver noise only. The reference case for everything else.
scn.name = 'baseline';
scn.description = 'Five air targets, 9-25 km, thermal noise only (no clutter, no jamming).';

% range (m), azimuth (deg), velocity [vx vy] (m/s), RCS (m^2), altitude (m)
scn.targets = [
    scene.target('name', 'T1', 'range', 14e3, 'az', -20, 'vel', [26 -75],  'rcs', 2,   'alt', 500)
    scene.target('name', 'T2', 'range', 18e3, 'az',  10, 'vel', [100 0],   'rcs', 3,   'alt', 1000)
    scene.target('name', 'T3', 'range', 25e3, 'az',  30, 'vel', [20 35],   'rcs', 5,   'alt', 3000)
    scene.target('name', 'T4', 'range',  9e3, 'az', -35, 'vel', [30 40],   'rcs', 0.5, 'alt', 100)
    scene.target('name', 'T5', 'range', 22e3, 'az',  -5, 'vel', [10 -110], 'rcs', 1,   'alt', 300)
];
scn.params.sim.duration = 15;
end
