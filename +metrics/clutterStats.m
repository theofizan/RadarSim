function dg = clutterStats(ctrl, world, diag_az, n_dwells)
%CLUTTERSTATS Check the simulated sea clutter against its model.
%   dg = metrics.clutterStats(ctrl, world, diag_az, n_dwells)
%   Clutter-only dwells (no receiver noise) across the search raster, 0.25 s apart so the
%   texture moves, give
%     cnr_emp / cnr_ana   clutter-to-noise per range bin after pulse compression vs the model
%     z_pdf_cell / z_pdf  amplitude histograms (unit mean power) of the scatterers and after
%                         compression, against Rayleigh and K (model shape and moment fit,
%                         <z^4>/<z^2>^2 = 2 (1 + 1/nu)), over a 2 km window past the blind zone
%   plus a full range-Doppler map (targets, clutter, noise) at diag_az before any MTI, in dB
%   over the receiver noise floor, and a sigma0 / K shape / CNR table vs range.
    if nargin < 4
        n_dwells = 40;
    end
    hw = ctrl.hw;
    wf = ctrl.wfm.forDwell('search');
    sea = world.sea;
    az_list = ctrl.sched.search_az;
    win_rows = wf.num_tx + 10 + (0:round(2e3/wf.dR));
    win_rows = win_rows(win_rows <= wf.num_samples);
    dg.R = (0:wf.num_samples-1) * wf.dR;
    dg.cnr_emp = zeros(1, wf.num_samples);
    dg.cnr_ana = zeros(1, wf.num_samples);
    dg.nu_model = 0;
    zc = [];
    zs = [];
    for i = 1:n_dwells
        az = az_list(mod(i-1, numel(az_list)) + 1);
        [cs, ~, a1, pm] = scene.sea.clutter(sea, hw, wf, az, (i-1)*0.25);
        Y = sigproc.pulseCompress(cs, wf);
        c = scene.sea.cnrCompressed(sea, hw, wf, az);
        [~, nu] = scene.sea.profile(sea, hw, wf, az);
        dg.cnr_emp = dg.cnr_emp + mean(abs(Y).^2, 1) / wf.ref_energy / n_dwells;
        dg.cnr_ana = dg.cnr_ana + c / n_dwells;
        dg.nu_model = dg.nu_model + mean(nu(1, win_rows)) / n_dwells;
        zc = [zc abs(a1(win_rows)) ./ sqrt(pm(win_rows))]; %#ok<AGROW>
        zs = [zs abs(Y(1, win_rows)) ./ sqrt(c(win_rows) * wf.ref_energy)]; %#ok<AGROW>
    end
    zc = zc(isfinite(zc));
    zs = zs(isfinite(zs));
    zc = zc / sqrt(mean(zc.^2));
    zs = zs / sqrt(mean(zs.^2));
    dg.nu_fit_cell = 1 / max(mean(zc.^4)/2 - 1, 1e-3);
    dg.nu_fit = 1 / max(mean(zs.^4)/2 - 1, 1e-3);
    dg.z_window = dg.R(win_rows([1 end]));
    dg.z = linspace(0, max([5, zc, zs]), 100);
    dz = dg.z(2) - dg.z(1);
    edges = [dg.z - dz/2, dg.z(end) + dz/2];
    dg.z_pdf_cell = histcounts(zc, edges) / (numel(zc) * dz);
    dg.z_pdf = histcounts(zs, edges) / (numel(zs) * dz);
    dg.pdf_ray = 2*dg.z .* exp(-dg.z.^2);
    dg.pdf_k_model = scene.sea.kPdf(dg.z, dg.nu_model);
    dg.pdf_k_fit = scene.sea.kPdf(dg.z, dg.nu_fit);
    dg.n_samples = numel(zs);

    % range-Doppler map with targets and clutter, before MTI, over the noise-only floor
    dw = struct('id', 0, 'type', 'search', 'az', diag_az, 't0', 1, 'mode', wf.name, ...
        'freq_offset', 0, 'track_id', NaN, 'duration', wf.duration);
    P = abs(sigproc.rangeDoppler(world.transmitReceive(dw, wf).sum, wf, 'none')).^2;
    P0 = abs(sigproc.rangeDoppler(world.noiseOnly(dw, wf).sum, wf, 'none')).^2;
    dg.rd = util.db(P / median(P0(:)));
    dg.rd_vel = wf.vel;
    dg.rd_az = diag_az;
    dg.prof = scene.sea.profileTable(sea, hw, wf, 2e3:1e3:wf.R_max);
    dg.ss = sea.ss;
    dg.pol = sea.pol;
    dg.model = sea.model;
    dg.R_min = wf.R_blind;
end
