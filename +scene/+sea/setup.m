function sea = setup(env, hw, min_res)
%SETUP Sea surface model for a Douglas sea state.
%   sea = scene.sea.setup(env, hw, min_res)
%     env      p.env (sea_state, sigma0_model, wind_az, multipath)
%     hw       config.derive output (radar height, polarization, wavelength)
%     min_res  finest range resolution of the radar's waveforms (m), sets the texture scale
%
%   Douglas sea state -> wind speed and average wave height (GIT model relations):
%     U = 3.16 SS^0.8 (m/s), h_av = 0.00452 U^2.5 (m), H1/3 ~ 1.6 h_av
%   Doppler: Gaussian spectrum, spread sigma_v = 0.101 U (Nathanson), mean drift toward the
%   radar looking upwind of ~0.25 U for HH and ~0.15 U for VV (HH sees more fast breaking
%   scatterers).
%   Texture: K travelling cosines at the wave group scale, twice the Pierson-Moskowitz peak
%   wavelength (lambda_p = 2 pi U^2 / (0.877^2 g)) but at least 10 range resolution cells, so
%   the texture is ~constant across the matched filter mainlobe (Ward's K shape is per
%   resolution cell); directions spread 25 deg about downwind.
%
%   Ref: [Horst78], [Nathanson91], [Ward13], [Pierson64] (docs/references.md)
    k = util.constants();
    ss = env.sea_state;
    sea.on = ~isempty(ss);
    if ~sea.on
        ss = 0;
    end
    sea.ss = ss;
    sea.h = hw.height;
    sea.pol = hw.pol;
    sea.model = env.sigma0_model;
    sea.wind_az = env.wind_az;
    sea.multipath = env.multipath;
    sea.U = 3.16 * ss^0.8;
    sea.h_av = 0.00452 * sea.U^2.5;
    sea.h_sig = 1.6 * sea.h_av;
    sea.ae = k.ae;
    sea.R_hor = sqrt(2*sea.ae*sea.h);

    Ud = max(sea.U, 1);
    sea.sigma_v = 0.101 * Ud;
    sea.v0 = (0.15 + 0.10*strcmp(hw.pol, 'HH')) * Ud;

    % Ward K shape polarization constant, and difference channel clutter power relative to sum
    % (Gaussian two-way pattern weighted by (km off/bw)^2: km^2/(16 ln 2))
    sea.k_pol = 1.39 + 0.70*strcmp(hw.pol, 'HH');
    sea.del_ratio = hw.km^2 / (16*log(2));

    K = 64;
    sea.lam_tex = max(2 * 2*pi*Ud^2 / (0.877^2*k.g), 10*min_res);
    sea.kx = zeros(K, 1); sea.ky = sea.kx; sea.wt = sea.kx; sea.ph = sea.kx;
    if sea.on
        kk = 2*pi/sea.lam_tex * exp(0.25*randn(K, 1));
        dir = env.wind_az + 180 + 25*randn(K, 1);
        sea.kx = kk .* sind(dir);
        sea.ky = kk .* cosd(dir);
        sea.wt = sqrt(k.g*kk); % deep water dispersion
        sea.ph = 2*pi*rand(K, 1);
    end
end
