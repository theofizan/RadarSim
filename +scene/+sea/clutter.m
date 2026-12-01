function [cs, cd, a1, pm] = clutter(sea, hw, wf, az, t)
%CLUTTER Compound Gaussian (K distributed) sea clutter for one dwell.
%   [cs, cd] = scene.sea.clutter(sea, hw, wf, az, t) returns sum and difference channel
%   clutter (pulses x range samples) for a beam at azimuth az, dwell centred at time t.
%   a1, pm: first pulse scatterer amplitudes and their mean power, for diagnostics.
%
%   One scatterer per range sample: power = mean (sigma0 x area) x gamma texture (fixed over
%   the dwell) x complex Gaussian speckle with a Gaussian Doppler spectrum (sets the pulse to
%   pulse decorrelation). Each scatterer returns a copy of the transmitted pulse.
%
%   Ref: [Ward13] ch. 3-5 (docs/references.md)
    M = wf.M;
    [cnr, nu, Rf] = scene.sea.profile(sea, hw, wf, az);
    on = cnr > 0;

    % texture: Gaussian wave field mapped to gamma(nu, 1/nu) through the CDFs
    % (memoryless nonlinear transform), correlated over ~ a wavelength in range, slow in time
    x = Rf(on) * sind(az);
    y = Rf(on) * cosd(az);
    gs = zeros(size(x));
    for i = 1:numel(sea.kx)
        gs = gs + cos(sea.kx(i)*x + sea.ky(i)*y - sea.wt(i)*t + sea.ph(i));
    end
    gs = gs * sqrt(2/numel(sea.kx));
    u = min(max(0.5*erfc(-gs/sqrt(2)), 1e-12), 1 - 1e-12);
    tex = zeros(size(cnr));
    tex(on) = gammaincinv(u, nu(on)) ./ nu(on);
    p = sum(cnr .* tex, 1); % independent range folds add in power

    % speckle: r(m) = exp(-2 (2 pi sigma_v m T / lambda)^2) exp(j 4 pi v_mean m T / lambda)
    vm = sea.v0 * cosd(az - sea.wind_az);
    m = (0:M-1)' * wf.PRI;
    r = exp(-2*(2*pi*sea.sigma_v/hw.lambda*m).^2) .* exp(1j*4*pi*vm/hw.lambda*m);
    [V, D] = eig(toeplitz(r, r'));
    Ls = V * diag(sqrt(max(real(diag(D)), 0)));
    N = wf.num_samples;
    w1 = util.complexNoise(M, N);
    w2 = util.complexNoise(M, N);
    a = [(Ls*w1) .* sqrt(p); (Ls*w2) .* sqrt(sea.del_ratio*p)];

    c = ifft(fft(a, wf.Nfft, 2) .* wf.TX, [], 2);
    cs = c(1:M, 1:N);
    cd = c(M+1:end, 1:N);
    a1 = a(1,:);
    pm = sum(cnr, 1);
end
