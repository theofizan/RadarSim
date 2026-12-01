function pfa = pfaTest(ctrl, world, n, types)
%PFATEST Empirical false alarm rate of each CFAR type on target-free dwells.
%   pfa = metrics.pfaTest(ctrl, world, n, types) runs n search dwells across the search raster
%   with targets and jammers off (receiver noise + clutter only), puts the same range-Doppler
%   maps through each CFAR type and counts threshold crossings per tested cell, overall and
%   on the clutter ridge (range bins with CNR > 0 dB, Doppler within 2 bins of the clutter
%   mean velocity).
    p = ctrl.p;
    hw = ctrl.hw;
    wf = ctrl.wfm.forDwell('search');
    az_list = ctrl.sched.search_az;
    dv = wf.vel(2) - wf.vel(1);
    cfars = cell(1, numel(types));
    alphas = zeros(1, numel(types));
    for j = 1:numel(types)
        cfars{j} = p.proc.cfar;
        cfars{j}.type = types{j};
        alphas(j) = sigproc.cfarAlpha(cfars{j}, wf.cfar_step, wf.M, p.proc.mti);
    end
    quiet = struct('targets', false, 'jammers', false);
    cnt = zeros(numel(types), 4); % crossings, cells, clutter crossings, clutter cells
    for i = 1:n
        az = az_list(mod(i-1, numel(az_list)) + 1);
        dw = struct('id', -i, 'type', 'search', 'az', az, 't0', (i-1)*wf.duration, 'mode', wf.name, ...
            'freq_offset', 0, 'track_id', NaN, 'duration', wf.duration);
        cube = world.transmitReceive(dw, wf, quiet);
        P = abs(sigproc.rangeDoppler(cube.sum, wf, p.proc.mti)).^2;
        clut = false(size(P));
        if world.sea.on
            vm = world.sea.v0 * cosd(az - world.sea.wind_az);
            clut(scene.sea.cnrCompressed(world.sea, hw, wf, az) > 1, abs(wf.vel - vm) <= 2*dv) = true;
        end
        for j = 1:numel(types)
            [~, ~, noise, cross] = sigproc.cfar2d(P, cfars{j}, alphas(j), wf.cfar_step, wf.num_tx);
            tested = isfinite(noise);
            cnt(j,:) = cnt(j,:) + [sum(cross(:) & tested(:)), sum(tested(:)), ...
                sum(cross(:) & tested(:) & clut(:)), sum(tested(:) & clut(:))];
        end
    end
    pfa.types = types;
    pfa.design = p.proc.cfar.pfa;
    pfa.counts = cnt;
    pfa.overall = cnt(:,1) ./ cnt(:,2);
    pfa.clutter = cnt(:,3) ./ max(cnt(:,4), 1);
    pfa.alpha_dB = util.db(alphas);
end
