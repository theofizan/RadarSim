function scn = raid()
%RAID A sixteen-aircraft raid in four groups, inbound from 20-28 km.
%   Many targets at once: association within groups, track load on the scheduler, and the
%   radar time saved by adaptive revisits. With sched.revisit = 'frame' every confirmed track
%   costs a dwell every frame, so sixteen tracks stretch the search scan; 'adaptive' revisits a
%   track only when its predicted angle uncertainty or age calls for it. Compare:
%   runScenario('raid', 'sched.revisit', 'frame') and look at viz.timeline(res).
scn.name = 'raid';
scn.description = 'Sixteen aircraft in four groups of four, inbound at 180-250 m/s; adaptive track revisits.';
groups = [
    % range (m), azimuth (deg), speed (m/s), heading offset from inbound (deg)
    26e3  -30  220   10
    22e3  -10  250    0
    28e3   12  180   -5
    24e3   32  200  -15
];
% each group: a lead and three wingmen, 400-800 m apart
offsets = [0 0; 600 -400; -600 -400; 0 -800];
names = {'A', 'B', 'C', 'D'};
k = 0;
for g = 1:size(groups, 1)
    c = util.polar2xy(groups(g,1), groups(g,2))';
    hdg = groups(g,2) + 180 + groups(g,4);
    u = [sind(hdg) cosd(hdg)];           % along track
    v = [cosd(hdg) -sind(hdg)];          % across track
    for w = 1:size(offsets, 1)
        k = k + 1;
        pos = c + offsets(w,1)*v - offsets(w,2)*u;
        tg(k, 1) = scene.target('name', sprintf('%s%d', names{g}, w), 'pos', pos, ...
            'speed', groups(g,3), 'heading', hdg, 'rcs', 2 + mod(k, 3), 'swerling', 1, ...
            'alt', 2000 + 300*w); %#ok<AGROW>
    end
end
scn.targets = tg;
scn.params.sched.revisit = 'adaptive';
scn.params.sim.duration = 15;
end
