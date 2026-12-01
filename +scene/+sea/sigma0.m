function s0 = sigma0(sea, psi, hw, look)
%SIGMA0 Mean sea reflectivity (linear m^2/m^2).
%   s0 = scene.sea.sigma0(sea, psi, hw, look)
%     psi   grazing angle (deg)
%     look  azimuth relative to upwind (deg), used by the GIT model
%
%   NRL (Gregers-Hansen & Mital 2012), 0.1-60 deg grazing, 0.5-35 GHz, SS 0-6:
%     s0(dB) = c1 + c2 log10(sin psi) + (27.5 + c3 psi) log10(f_GHz) / (1 + 0.95 psi)
%              + c4 (SS+1)^(1/(2 + 0.085 psi + 0.033 SS)) + c5 psi^2
%   GIT (Horst, Dyer & Tuley 1978), 1-100 GHz, 0.1-10 deg grazing (psi in rad, lambda in m):
%     roughness     s_phi = (14.4 lambda + 5.5) psi h_av / lambda
%     interference  A_i = s_phi^4 / (1 + s_phi^4)
%     up/downwind   A_u = exp(0.2 cos(phi) (1 - 2.8 psi) (lambda + 0.015)^-0.4)
%     wind          A_w = (1.94 U / (1 + U/15.4))^(1.1 (lambda + 0.015)^-0.4)
%     s0_HH = 3.9e-6 lambda psi^0.4 A_i A_u A_w
%     s0_VV(dB) = s0_HH(dB) - 1.05 ln(h_av + 0.015) + 1.09 ln(lambda) + 1.27 ln(psi + 1e-4) + 9.7  (< 3 GHz)
%               = s0_HH(dB) - 1.73 ln(h_av + 0.015) + 3.76 ln(lambda) + 2.46 ln(psi + 1e-4) + 22.2 (3-10 GHz)
%
%   Ref: [GregersHansen12], [Horst78] (docs/references.md)
    switch sea.model
        case 'NRL'
            if strcmp(sea.pol, 'HH')
                c = [-73.00 20.78 7.351 25.65 0.00540];
            else
                c = [-50.79 25.93 0.7093 21.58 0.00211];
            end
            p = min(psi, 60);
            dB = c(1) + c(2)*log10(sind(p)) + (27.5 + c(3)*p) .* log10(hw.fc/1e9) ./ (1 + 0.95*p) ...
                + c(4)*(sea.ss + 1).^(1 ./ (2 + 0.085*p + 0.033*sea.ss)) + c(5)*p.^2;
        case 'GIT'
            lam = hw.lambda;
            p = min(psi, 10) * pi/180;
            q = (lam + 0.015)^(-0.4);
            sphi = (14.4*lam + 5.5) * p * sea.h_av / lam;
            Ai = sphi.^4 ./ (1 + sphi.^4);
            Au = exp(0.2*cosd(look)*(1 - 2.8*p)*q);
            Aw = (1.94*sea.U / (1 + sea.U/15.4))^(1.1*q);
            dB = 10*log10(3.9e-6 * lam * p.^0.4 .* Ai .* Au * Aw);
            if strcmp(sea.pol, 'VV')
                if hw.fc < 3e9
                    dB = dB - 1.05*log(sea.h_av + 0.015) + 1.09*log(lam) + 1.27*log(p + 1e-4) + 9.7;
                else
                    dB = dB - 1.73*log(sea.h_av + 0.015) + 3.76*log(lam) + 2.46*log(p + 1e-4) + 22.2;
                end
            end
    end
    s0 = 10.^(dB/10);
end
