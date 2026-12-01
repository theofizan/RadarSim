function [cnr, nu, Rf, psi] = profile(sea, hw, wf, az)
%PROFILE Mean clutter power and K shape along one beam, for each range fold.
%   [cnr, nu, Rf, psi] = scene.sea.profile(sea, hw, wf, az)
%   Rows are range folds (second-time-around clutter out to the horizon), columns are range
%   samples. cnr is the clutter power per scatterer (one per range sample) relative to the
%   noise per sample, before pulse compression.
%
%   Grazing angle on a 4/3 earth: sin(psi) = h/R + h^2/(2 ae R) - R/(2 ae), none past the horizon.
%   Scatterer RCS = sigma0 R theta_eff dR / cos(psi), theta_eff = integral of the two-way
%   Gaussian beam = 0.753 theta_3dB (fan beam in elevation, sidelobe clutter ignored).
%   Ward, Tough & Watts empirical K shape (resolution cell area Ac in m^2, 0.1-10 deg):
%     log10(nu) = 2/3 log10(psi_deg) + 5/8 log10(Ac) - k_pol - cos(2 theta_swell)/3
%
%   Ref: [Ward13] ch. 4, [Skolnik08] ch. 15 (docs/references.md)
    folds = scene.sea.folds(sea, wf);
    n = 0:wf.num_samples-1;
    th = hw.beamwidth*pi/180;
    th_eff = th * sqrt(pi/(8*log(2)));
    look = az - sea.wind_az;
    cnr = zeros(folds, wf.num_samples);
    psi = cnr;
    Rf = cnr;
    nu = ones(folds, wf.num_samples);
    for f = 1:folds
        R = n*wf.dR + (f-1)*wf.R_max;
        sp = sea.h./R + sea.h^2./(2*sea.ae*R) - R/(2*sea.ae);
        ok = R > sea.h & sp > 0;
        p = asind(min(sp(ok), 1));
        area = R(ok) * th_eff * wf.dR ./ cosd(min(p, 80));
        cnr(f,ok) = hw.snr_const * scene.sea.sigma0(sea, p, hw, look) .* area ./ R(ok).^4;
        Ac = wf.range_res * R(ok) * th;
        lnu = 2/3*log10(min(max(p, 0.1), 10)) + 5/8*log10(Ac) - sea.k_pol - cosd(2*look)/3;
        nu(f,ok) = min(max(10.^lnu, 0.1), 100);
        Rf(f,:) = R;
        psi(f,ok) = p;
    end
end
