function scn = crossing()
%CROSSING Two aircraft whose tracks cross, plus a third overtaking along the same bearing.
%   The crossing pair pass within a few hundred metres of each other around t = 8 s, which
%   tests gating and nearest neighbour association: a swap shows up as a jump in the track
%   error plot.
scn.name = 'crossing';
scn.description = 'Two aircraft crossing at 8 s, and an overtaking pair on one bearing passing at 10 s.';
% both crossers reach (0, 16 km) at t = 8 s from opposite sides
t_x = 8;
p_x = [0 16e3];
v_a = [150 -40];
v_b = [-140 -60];
scn.targets = [
    scene.target('name', 'CrossA', 'pos', p_x - v_a*t_x, 'vel', v_a, 'rcs', 2, 'alt', 2000)
    scene.target('name', 'CrossB', 'pos', p_x - v_b*t_x + [0 300], 'vel', v_b, 'rcs', 2, 'alt', 2500)
    % same bearing, inbound; the chaser closes the 1 km gap at 100 m/s and passes at t = 10 s
    scene.target('name', 'Lead',   'range', 20e3, 'az', 25, 'speed', 120, 'heading', 205, 'rcs', 3)
    scene.target('name', 'Chaser', 'range', 21e3, 'az', 25, 'speed', 220, 'heading', 205, 'rcs', 3)
];
scn.params.sim.duration = 15;
end
