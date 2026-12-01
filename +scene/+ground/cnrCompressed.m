function c = cnrCompressed(gnd, hw, wf)
%CNRCOMPRESSED Mean ground clutter-to-noise per range bin after pulse compression.
    th_eff = hw.beamwidth*pi/180 * sqrt(pi/(8*log(2)));
    R = (0:wf.num_samples-1) * wf.dR;
    ok = R > gnd.h & R <= gnd.max_range;
    psi = asin(min(gnd.h ./ R(ok), 1));
    pwr = zeros(size(R));
    pwr(ok) = hw.snr_const * gnd.gamma * sin(psi) .* (R(ok) * th_eff * wf.dR ./ cos(psi)) ./ R(ok).^4;
    c = conv(pwr, wf.acf2) / wf.ref_energy;
    c = c(wf.num_tx : wf.num_tx + wf.num_samples - 1);
end
