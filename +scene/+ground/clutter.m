function [cs, cd] = clutter(gnd, hw, wf, ~)
%CLUTTER Distributed ground clutter for one dwell (sum and difference channels).
%   [cs, cd] = scene.ground.clutter(gnd, hw, wf, az)   (az unused: the clutter is uniform in azimuth)
%   One scatterer per range sample with mean power sigma0 x area / R^4, sigma0 = gamma
%   sin(psi), psi = asin(h/R) (flat earth, short range); range folds out to max_range add in
%   power. Complex Gaussian (Rayleigh) amplitude, correlated from pulse to pulse with a
%   Gaussian Doppler spectrum of rms velocity gnd.spread centered on zero, made by filtering
%   white noise in the Doppler domain (cheap for long dwells). Each scatterer returns a copy
%   of the transmitted pulse.
%
%   Ref: [Skolnik08] ch. 16, [Richards14] ch. 2 (docs/references.md)
    M = wf.M;
    N = wf.num_samples;
    th_eff = hw.beamwidth*pi/180 * sqrt(pi/(8*log(2)));   % integral of the two-way beam
    n = 0:N-1;
    pwr = zeros(1, N);
    folds = max(1, ceil(min(gnd.max_range, 8*wf.R_amb) / wf.R_amb));
    for f = 1:folds
        R = n*wf.dR + (f-1)*wf.R_amb;
        ok = R > gnd.h & R <= gnd.max_range;
        psi = asin(min(gnd.h ./ R(ok), 1));
        area = R(ok) * th_eff * wf.dR ./ cos(psi);
        pwr(ok) = pwr(ok) + hw.snr_const * gnd.gamma * sin(psi) .* area ./ R(ok).^4;
    end
    % slow-time correlation: Gaussian Doppler spectrum, unit power
    fd = ifftshift((-floor(M/2):ceil(M/2)-1)') * wf.PRF / M;
    sig_f = max(2 * gnd.spread / hw.lambda, wf.PRF / M / 20);   % at least a 20th of a bin
    H = exp(-fd.^2 / (4*sig_f^2));
    H = H / sqrt(mean(H.^2));
    a = ifft(fft(util.complexNoise(M, N), [], 1) .* H, [], 1) .* sqrt(pwr);
    b = ifft(fft(util.complexNoise(M, N), [], 1) .* H, [], 1) .* sqrt(gnd.del_ratio * pwr);
    c = ifft(fft([a; b], wf.Nfft, 2) .* wf.TX, [], 2);
    cs = c(1:M, 1:N);
    cd = c(M+1:end, 1:N);
end
