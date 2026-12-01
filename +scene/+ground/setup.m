function gnd = setup(env, hw, sector)
%SETUP Simple land clutter for a short-range radar: constant-gamma ground plus discretes.
%   gnd = scene.ground.setup(env, hw, sector)
%     env.ground fields
%       on          ground clutter on/off
%       gamma_dB    constant-gamma reflectivity, sigma0 = gamma sin(grazing) (typical -10 dB
%                   urban, -15 dB wooded / campus, -25 dB flat open ground)
%       spread_mps  rms intrinsic motion (windblown foliage ~0.1-0.3 m/s; buildings ~0)
%       max_range   ground clutter ends here (m): terrain or buildings mask what lies beyond
%       discretes   number of strong stationary scatterers (buildings, poles, vehicles parked)
%       discrete_rcs_dB  [min max] of their RCS (dBsm), uniform in dB
%     sector   search sector (deg); discretes are spread over it, 5 deg either side
%   Deliberately simple: a campus radar mostly needs ground clutter at zero Doppler, a few
%   bright stationary objects and the right power level; the K-distributed sea model is
%   still available through env.sea_state for maritime work.
%
%   Ref: [Skolnik08] ch. 16, [POMR10] ch. 5 (docs/references.md)
    g = env.ground;
    gnd.on = g.on;
    gnd.gamma = util.undb(g.gamma_dB);
    gnd.spread = g.spread_mps;
    gnd.max_range = g.max_range;
    gnd.h = hw.height;
    gnd.del_ratio = hw.km^2 / (16*log(2));
    n = g.discretes * g.on;
    az = sector(1) - 5 + (diff(sector) + 10) * rand(1, n);
    rmax = min(g.max_range, 3e3);
    R = max(gnd.h * 3, 50) + (rmax - max(gnd.h * 3, 50)) * rand(1, n);
    gnd.discrete_pos = util.polar2xy(R, az);
    gnd.discrete_rcs = util.undb(g.discrete_rcs_dB(1) + diff(g.discrete_rcs_dB) * rand(1, n));
end
