function scn = popup()
%POPUP Low fast targets that appear late and fluctuate: a sea skimmer and a pop-up threat.
%   Swerling 1 RCS (one draw per dwell), so search detection is not certain and confirmation
%   can take a few scans. The skimmer appears at t = 4 s at 12 km, the pop-up at t = 8 s.
%   Both close faster than the 125 m/s unambiguous velocity, so their Doppler aliases and
%   cannot seed the track velocity (track.doppler_init off, wide initial velocity sigma).
%   Sea state 2 clutter is handled with a range-only OS-CFAR and a 3-pulse MTI.
%
%   Try: set the Popup's speed to 250 m/s. That is the MTI's first blind speed (2 x 124.9 m/s
%   closing): its Doppler aliases to zero, the canceller removes it along with the clutter and
%   it is never detected. Two fixes: 'proc.mti', 'none' (at the cost of more clutter false
%   alarms), or staggered PRFs, 'waveform.modes.search.PRF', [5e3 5.6e3] and the same for
%   'waveform.modes.track.PRF': the 5.6 kHz dwells have different blind speeds and see it
%   (each PRF covers the other's; the 280 m/s skimmer is blind at 5.6 kHz instead).
scn.name = 'popup';
scn.description = 'Swerling 1 sea skimmer appearing at 4 s plus a pop-up at 8 s, over sea state 2.';
scn.targets = [
    scene.target('name', 'Skimmer', 'range', 12e3, 'az', 20, 'speed', 280, 'heading', 200, ...
        'rcs', 0.5, 'swerling', 1, 'alt', 5, 't_on', 4)
    scene.target('name', 'Popup', 'range', 10e3, 'az', -15, 'speed', 220, 'heading', 165, ...
        'rcs', 1, 'swerling', 1, 'alt', 300, 't_on', 8)
    scene.target('name', 'Patrol', 'range', 16e3, 'az', 0, 'speed', 120, 'heading', 120, ...
        'rcs', 5, 'swerling', 1, 'alt', 2000)
];
scn.params.env.sea_state = 2;
scn.params.env.multipath = true;
scn.params.proc.cfar.type = 'OS';
scn.params.proc.cfar.guard = [2 0];
scn.params.proc.cfar.ref = [12 0];
scn.params.proc.mti = '3pulse';
% faster than the unambiguous velocity: start tracks from zero velocity with a wide sigma
scn.params.track.doppler_init = false;
scn.params.track.init_vel_sigma = 300;
scn.params.sim.duration = 15;
end
