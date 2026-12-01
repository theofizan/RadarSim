function scn = formation()
%FORMATION Closely spaced formation: resolution in range and angle.
%   A pair 150 m apart in range on the same bearing (resolved: range resolution 30 m) and a
%   pair 1 deg apart in azimuth at the same range (unresolved: inside one 3 deg beam, so the
%   monopulse reports one centroid and one track forms).
scn.name = 'formation';
scn.description = 'Two-ship formations: 150 m in-trail (range resolved) and 1 deg abreast (not resolved).';
v = 200 * [sind(190) cosd(190)];
p1 = util.polar2xy(20e3, -15)';
p2 = util.polar2xy(17e3, 20)';
scn.targets = [
    scene.target('name', 'Lead1',  'pos', p1,               'vel', v, 'rcs', 3)
    scene.target('name', 'Trail1', 'pos', p1 - 150*v/200,   'vel', v, 'rcs', 3)
    scene.target('name', 'Left2',  'pos', p2,               'vel', v, 'rcs', 3)
    scene.target('name', 'Right2', 'pos', util.polar2xy(17e3, 21)', 'vel', v, 'rcs', 3)
];
scn.params.sim.duration = 12;
end
