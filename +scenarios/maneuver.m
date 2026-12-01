function scn = maneuver()
%MANEUVER Targets that turn or change speed, defined with paths and waypoints.
%   Fighter: inbound at 250 m/s, then a 6 g left turn (1 km radius, 90 deg in 6.3 s) onto an
%   easterly course, built as a path of points along the arc.
%   Helo: a 300 m box at 60 m/s (path + speed).
%   Dash: timed waypoints, cruising at 150 m/s then doubling its speed at t = 8 s.
%   A single constant velocity Kalman filter with the default q = 3 m/s^2 lags in the turn
%   and after the speed step and drops the tracks (8 tracks for 3 targets); q = 20 holds them
%   but is noisier on straight legs. This scenario uses the IMM filter (quiet q = 3 and
%   manoeuvre q = 40 models), which holds all three with the lowest error. Compare
%   runScenario('maneuver', 'track.filter', 'cv') and ..., 'track.filter', 'cv', 'track.q', 20).
scn.name = 'maneuver';
scn.description = 'A fighter in a 6 g turn, a helicopter flying a box, and a target that doubles its speed.';

% fighter: south from (-3, 22) km, turn east about the centre (-2, 20.5) km, radius 1 km
R = 1e3;
th = linspace(180, 270, 10)';
arc = [-2e3 20.5e3] + R*[cosd(th) sind(th)];
fighter_path = [-3e3 22e3; arc; 3e3 19.5e3];

% dash: along a 300 deg course, 150 m/s for 8 s then 300 m/s
p0 = [6e3 17e3];
u = [sind(300) cosd(300)];
dash_wp = [0 p0; 8 p0 + 150*8*u; 20 p0 + (150*8 + 300*12)*u];

scn.targets = [
    scene.target('name', 'Fighter', 'path', fighter_path, 'speed', 250, 'rcs', 4, 'alt', 3000)
    scene.target('name', 'Helo', 'path', [
         6.0e3   9.0e3
         6.3e3   9.0e3
         6.3e3   9.3e3
         6.0e3   9.3e3
         6.0e3   9.0e3], 'speed', 60, 'rcs', 5, 'alt', 150)
    scene.target('name', 'Dash', 'waypoints', dash_wp, 'rcs', 2, 'alt', 1000)
];
scn.params.sim.duration = 20;
scn.params.track.filter = 'imm';
end
