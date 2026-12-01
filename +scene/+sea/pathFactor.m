function F = pathFactor(sea, hw, R, ht)
%PATHFACTOR One-way flat earth two-ray propagation factor over the sea.
%   F = 1 + rho Gamma exp(-j k delta), delta = 2 h_r h_t / R. Apply twice (four rays) for the
%   radar's out and back paths; the elevation beam is assumed to cover target and image.
%   Gamma: Fresnel reflection of sea water, eps = 70 - j 60 lambda sigma, sigma = 4 S/m
%   rho: Ament rough surface factor exp(-2 (2 pi sigma_h sin(psi) / lambda)^2), sigma_h = H1/3 / 4
%
%   Ref: [Blake80] ch. 6, [Ament53] (docs/references.md)
    psi = atan((sea.h + ht) / R);
    d = 2*sea.h*ht / R;
    er = 70 - 1j*60*hw.lambda*4;
    s = sqrt(er - cos(psi)^2);
    if strcmp(sea.pol, 'HH')
        G = (sin(psi) - s) / (sin(psi) + s);
    else
        G = (er*sin(psi) - s) / (er*sin(psi) + s);
    end
    rho = exp(-2*(2*pi*(sea.h_sig/4)*sin(psi)/hw.lambda)^2);
    F = 1 + rho*G*exp(-1j*2*pi*d/hw.lambda);
end
