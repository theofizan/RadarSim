function scn = campus()
%CAMPUS The radar you would build: an SDR radar on a 10 m rooftop watching a campus.
%   config.preset('campus_sdr'): 5.8 GHz ISM, 20 MS/s, 1 W, 8-element patch arrays, full
%   duplex with -60 dB transmit/receive isolation, mechanically scanned, track while scan.
%   Targets are what you can actually fly, walk or drive: two small drones (Swerling 1,
%   0.02-0.05 m^2), three pedestrians on a walkway, a cyclist and a car on the ring road.
%   The scene adds constant-gamma ground clutter, 25 bright stationary discretes (buildings,
%   light poles) and the direct transmit leakage; the zero-Doppler canceler, a 0.4 m/s
%   Doppler notch and a range-only CFAR separate the movers from all of it. The 82 ms dwell's
%   Doppler gain carries the drones (256 pulses lose them); windblown foliage is the walkers'
%   limit ('env.ground.spread_mps', 0.6 loses them). docs/campus_radar.md has the numbers.
%   Try: runScenario('campus', 'sim.display', 'console'), viz.AntennaExplorer('campus'),
%   metrics.performance('campus').
scn.name = 'campus';
scn.description = 'SDR radar on a rooftop: drones, pedestrians, a cyclist and a car over ground clutter.';
scn.params = config.preset('campus_sdr');
scn.params.sim.duration = 20;

% a walkway running away from the building, a ring road, and two drones inbound (m, x east)
walk = [100 250; 130 420; 160 600];
road = [-500 300; -200 500; 200 650; 500 600; 700 400];
scn.targets = [
    scene.target('name', 'Drone1', 'waypoints', [0 -200 900; 12 -150 700; 20 0 600], ...
        'rcs', 0.02, 'swerling', 1, 'alt', 60)
    scene.target('name', 'Drone2', 'range', 700, 'az', 25, 'speed', 10, 'heading', 205, ...
        'rcs', 0.05, 'swerling', 1, 'alt', 80)
    scene.target('name', 'Walker1', 'path', walk, 'speed', 1.4, 'rcs', 0.5, 'swerling', 1, 'alt', 1)
    scene.target('name', 'Walker2', 'path', walk + [6 4], 'speed', 1.3, 'rcs', 0.5, 'swerling', 1, 'alt', 1)
    scene.target('name', 'Walker3', 'path', flipud(walk) + [-8 0], 'speed', 1.5, 'rcs', 0.5, 'swerling', 1, 'alt', 1)
    scene.target('name', 'Cyclist', 'range', 600, 'az', -30, 'speed', 6, 'heading', 150, 'rcs', 1, ...
        'swerling', 1, 'alt', 1)
    scene.target('name', 'Car', 'path', road, 'speed', 12, 'rcs', 10, 'swerling', 1, 'alt', 1)
];
end
