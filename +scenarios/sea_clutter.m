function scn = sea_clutter()
%SEA_CLUTTER Ship-mast radar in sea state 3 with the baseline targets plus a slow boat.
%   K distributed NRL sea clutter, HH, out to the ~18 km horizon of a 20 m mast.
%   The clutter ridge is narrower than one Doppler bin, so a CFAR window that also averages
%   across Doppler mixes clean noise bins into the clutter bin's estimate and the threshold
%   is far too low there (~15 false detections per dwell with the default 2D window). Here the
%   CFAR estimates along range only, per Doppler bin (ordered statistic, robust to the spiky
%   K-distributed texture), and a 3-pulse MTI cancels most of the clutter first. The boat at
%   ~8 m/s survives the MTI. Compare: runScenario('sea_clutter', 'proc.mti', 'none',
%   'proc.cfar.guard', [2 1], 'proc.cfar.ref', [8 2]) is the unprotected processor.
scn = scenarios.baseline();
scn.name = 'sea_clutter';
scn.description = 'Sea state 3 (HH, 20 m mast): baseline targets + a slow boat in the clutter; range-only OS-CFAR + MTI.';
scn.targets(end+1) = scene.target('name', 'Boat', 'range', 7e3, 'az', 15, 'vel', [-2.07 -7.73], ...
    'rcs', 10, 'alt', 3);
scn.params.env.sea_state = 3;
scn.params.env.sigma0_model = 'NRL';
scn.params.radar.height = 20;
scn.params.radar.pol = 'HH';
scn.params.proc.cfar.type = 'OS';
scn.params.proc.cfar.guard = [2 0];      % range-only window: [range doppler]
scn.params.proc.cfar.ref = [12 0];
scn.params.proc.mti = '3pulse';
scn.params.sim.duration = 15;
scn.params.sim.clutter_diag = true;
scn.params.sim.diag_az = 15;
end
