function printSetup(ctrl, world, scn)
%PRINTSETUP Print the radar, waveform, environment and threat setup of a run.
    p = ctrl.p;
    hw = ctrl.hw;
    fprintf('\n=== Scenario: %s ===\n', scn.name);
    if ~isempty(scn.description)
        fprintf('%s\n', scn.description);
    end
    fprintf('\nRadar: %.2f GHz, %.0f W peak, G %.0f dB, NF %.0f dB, losses %.0f dB, fs %.1f MHz\n', ...
        hw.fc/1e9, p.radar.Pt, p.radar.G_dB, p.radar.NF_dB, p.radar.loss_dB, hw.fs/1e6);
    fprintf('       single pulse SNR per sample, 1 m^2 at %.0f km: %.1f dB\n', hw.R_ref/1e3, hw.snr_ref_dB);
    fprintf('       beam %.1f deg, sidelobes %.0f dB, monopulse slope %.2f, height %.0f m, %s\n', ...
        hw.beamwidth, p.radar.sidelobe_dB, hw.km, hw.height, hw.pol);
    fprintf('Search: %g to %g deg, %d beams, %d per segment; track dwells within +/-%g deg\n', ...
        p.sched.search_sector, numel(ctrl.sched.search_az), p.sched.beams_per_segment, p.sched.max_track_az);
    fprintf('\nWaveform modes:\n');
    disp(ctrl.wfm.summary());
    fprintf('Processing: CFAR %s (Pfa %.0e), MTI %s', p.proc.cfar.type, p.proc.cfar.pfa, p.proc.mti);
    if p.proc.notch_v > 0
        fprintf(', notch +/- %.1f m/s', p.proc.notch_v);
    end
    fprintf('\n');
    eccm = {};
    if p.eccm.agile_channels > 1
        eccm{end+1} = sprintf('frequency agility x%d (%.0f MHz steps)', p.eccm.agile_channels, p.eccm.agile_step/1e6);
    end
    if p.eccm.slc, eccm{end+1} = 'sidelobe canceller'; end
    if p.eccm.hoj, eccm{end+1} = 'home-on-jam'; end
    if ~isempty(eccm)
        fprintf('ECCM: %s\n', strjoin(eccm, ', '));
    end

    sea = world.sea;
    if sea.on
        wf = ctrl.wfm.forDwell('search');
        fprintf('\nSea state %d, %s %s: wind %.1f m/s, H1/3 %.2f m, horizon %.1f km, %d range folds\n', ...
            sea.ss, sea.pol, sea.model, sea.U, sea.h_sig, sea.R_hor/1e3, scene.sea.folds(sea, wf));
        fprintf('Clutter Doppler: mean %.2f m/s looking upwind, spread %.2f m/s\n', sea.v0, sea.sigma_v);
        prof = scene.sea.profileTable(sea, hw, wf, [5e3 10e3 15e3 20e3]);
        fprintf('  Range(km)  Graze(deg)  sigma0(dB)  K shape  CNR(dB, 1 pulse after PC)\n');
        fprintf('  %8.0f  %10.2f  %10.1f  %7.2f  %8.1f\n', [prof(:,1)/1e3, prof(:,2:end)]');
    else
        fprintf('\nNo sea clutter\n');
    end

    fprintf('\nTargets:\n');
    fprintf('  %-10s %8s %8s %8s %8s %6s %4s %8s\n', 'Name', 'R0(km)', 'Az0(deg)', 'Speed', 'RCS', 'Alt', 'SW', 'Window');
    for k = 1:numel(world.targets)
        tg = world.targets(k);
        [R0, az0] = util.xy2polar(scene.targetState(tg, max(tg.t_on, 0)));
        win = '';
        if tg.t_on > 0 || isfinite(tg.t_off)
            win = sprintf('%g-%g s', tg.t_on, tg.t_off);
        end
        fprintf('  %-10s %8.1f %8.1f %8.0f %8.2f %6.0f %4d %8s\n', tg.name, R0/1e3, az0, norm(tg.vel), ...
            tg.rcs, tg.alt, tg.swerling, win);
    end
    for k = 1:numel(world.jammers)
        j = world.jammers(k);
        if k == 1, fprintf('\nJammers:\n'); end
        where = sprintf('at (%.0f, %.0f) km', j.pos0/1e3);
        if strcmp(j.type, 'SSJ')
            where = ['on ' j.host];
        end
        jnr20 = j.erp * hw.G * hw.lambda^2 / ((4*pi)^2 * hw.R_ref^2 * hw.N0);
        fprintf('  %s: %s %s, ERP %.3g W (J/N %.0f dB at 20 km mainlobe), %.1f MHz spot at %+.1f MHz\n', ...
            j.name, j.type, where, j.erp, util.db(jnr20), j.Bj/1e6, j.fj/1e6);
        if strcmp(j.type, 'SSJ')
            h = find(strcmp({world.targets.name}, j.host), 1);
            [R_bt, frac] = metrics.burnThrough(world, k, ctrl.wfm.forDwell('search'), world.targets(h).rcs);
            fprintf('     spot covers %.0f%% of the waveform energy, burn-through ~%.1f km\n', 100*frac, R_bt/1e3);
        end
    end
    fprintf('\n');
end
