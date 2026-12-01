function c = cnrCompressed(sea, hw, wf, az)
%CNRCOMPRESSED Mean clutter-to-noise per range bin after pulse compression (single pulse).
%   Noise is referred through the same matched filter, so this is what the detector sees.
    cnr = sum(scene.sea.profile(sea, hw, wf, az), 1);
    c = conv(cnr, wf.acf2) / wf.ref_energy;
    c = c(wf.num_tx : wf.num_tx + wf.num_samples - 1);
end
