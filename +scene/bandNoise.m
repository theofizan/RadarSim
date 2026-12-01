function n = bandNoise(M, N, mask)
%BANDNOISE Complex noise confined to the frequency bins in mask (1 x N logical).
%   Same density in band as unit-power white noise, zero out of band.
    w = util.complexNoise(M, N);
    n = ifft(fft(w, [], 2) .* mask, [], 2);
end
