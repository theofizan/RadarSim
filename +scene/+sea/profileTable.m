function tab = profileTable(sea, hw, wf, Rq)
%PROFILETABLE [range, grazing (deg), sigma0 (dB), K shape, CNR after compression (dB)] at
%   ranges Rq (m), beam at 0 deg azimuth.
    [~, nu, ~, psi] = scene.sea.profile(sea, hw, wf, 0);
    c = scene.sea.cnrCompressed(sea, hw, wf, 0);
    i = min(round(Rq/wf.dR) + 1, wf.num_samples);
    s0 = scene.sea.sigma0(sea, psi(1,i), hw, -sea.wind_az);
    tab = [Rq(:), psi(1,i)', 10*log10(s0(:)), nu(1,i)', 10*log10(c(i))'];
end
