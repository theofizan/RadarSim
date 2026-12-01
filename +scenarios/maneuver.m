function scn = maneuver()
%MANEUVER Targets that turn, defined with waypoints and paths.
%   A fighter runs in, breaks 90 degrees and runs out; a helicopter flies a 300 m box. The
%   constant velocity filter lags through the turns; raise track.q to trade noise for less lag.
scn.name = 'maneuver';
scn.description = 'A fighter that breaks 90 deg (waypoints) and a helicopter flying a box (path + speed).';
scn.targets = [
    % inbound at 250 m/s, hard turn east between 6 and 7.5 s, then away to the north-east
    scene.target('name', 'Fighter', 'waypoints', [
         0     -3e3    22e3
         6     -3e3    20.5e3
         7.5   -2e3    20e3
        20      1e3    22e3], 'rcs', 4, 'alt', 3000)
    % 300 m box at 60 m/s, one lap every 20 s
    scene.target('name', 'Helo', 'path', [
         6.0e3   9.0e3
         6.3e3   9.0e3
         6.3e3   9.3e3
         6.0e3   9.3e3
         6.0e3   9.0e3], 'speed', 60, 'rcs', 5, 'alt', 150)
    scene.target('name', 'Straight', 'range', 18e3, 'az', -25, 'speed', 180, 'heading', 120, 'rcs', 2)
];
scn.params.sim.duration = 20;
scn.params.track.q = 10;
end
