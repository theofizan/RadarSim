function perf = performance(scn, varargin)
%PERFORMANCE Radar design numbers from the parameters alone (no simulation).
%   metrics.performance('baseline')                   print the summary and plot SNR vs range
%   perf = metrics.performance(scn, 'path', value, ...) same overrides as runScenario
%   perf = metrics.performance(..., 'plot', false)
%
%   For each waveform mode:
%     resolution, unambiguous range / velocity, blind range, duty, dwell time, processing gain
%     SNR in the range-Doppler cell vs range: SNR_cell(R) = snr_const RCS / R^4 x Gp / L_extra
%       Gp = pulse compression gain x Doppler coherent gain (Hamming), L_extra = extra losses
%       for a target not on beam center / bin center (perf_loss_dB, default 3 dB)
%     detection range for Pd 0.5 and 0.9 on Swerling 1 targets of 0.1, 1 and 10 m^2, using the
%       CA-CFAR relation Pd = (1 + alpha / (N (1 + SNR)))^-N (exact for CA, close for the others);
%       ranges past R_max are marked, since those targets fold to a shorter apparent range
%   and the search timeline: beams per scan, scan time, frame time with no tracks.
%
%   Ref: [Skolnik08] ch. 2, [Richards14] ch. 6, [Finn68] (docs/references.md)
    o = struct('plot', true, 'perf_loss_dB', 3, 'rcs', [0.1 1 10], 'pd', [0.5 0.9]);
    keep = true(size(varargin));
    for i = 1:2:numel(varargin)
        if isfield(o, varargin{i})
            o.(varargin{i}) = varargin{i+1};
            keep([i i+1]) = false;
        end
    end
    [p, scn] = config.build(scn, varargin{keep});
    hw = config.derive(p);
    wfm = waveform.WaveformManager(p, hw);
    proc = sigproc.SignalProcessor(p, hw);
    sched = scheduler.Scheduler(p, hw, wfm);

    perf.name = scn.name;
    perf.snr_ref_dB = hw.snr_ref_dB;
    perf.loss_dB = o.perf_loss_dB;
    perf.rcs = o.rcs;
    perf.pd = o.pd;
    names = wfm.modeNames();
    for k = 1:numel(names)
        wf = wfm.get(names{k});
        Me = wf.M - strcmp(p.proc.mti, '2pulse') - 2*strcmp(p.proc.mti, '3pulse');
        w = util.hammingWindow(Me);
        Gp = wf.pc_gain * sum(w)^2 / sum(w.^2);
        win = sigproc.cfarWindow(p.proc.cfar, wf.cfar_step);
        N = sum(win(:));
        alpha = proc.alpha(wf);
        snr_req = alpha ./ (N * (o.pd.^(-1/N) - 1)) - 1;   % Swerling 1, CA-CFAR
        m.name = names{k};
        m.wf = wf;
        m.Gp_dB = util.db(Gp);
        m.cfar_alpha_dB = util.db(alpha);
        m.snr_req_dB = util.db(snr_req);
        % detection range: snr_const rcs Gp / (L R^4) = snr_req
        m.R_det = (hw.snr_const * o.rcs(:) * Gp ./ (util.undb(o.perf_loss_dB) * snr_req(:)')).^(1/4);
        perf.modes(k) = m;
    end
    wf = wfm.forDwell('search');
    perf.beams = numel(sched.search_az);
    slot = max(wf.duration, p.sched.dwell_slot);
    perf.dwell_rate = 1 / slot;
    perf.scan_time = perf.beams * slot;
    perf.frame_time = p.sched.beams_per_segment * slot;

    fprintf('\n=== Performance: %s ===\n', scn.name);
    fprintf('Single pulse SNR per sample, 1 m^2 at %.0f km: %.1f dB; extra losses assumed %.1f dB\n', ...
        hw.R_ref/1e3, hw.snr_ref_dB, o.perf_loss_dB);
    for k = 1:numel(perf.modes)
        m = perf.modes(k);
        wf = m.wf;
        fprintf('\nMode ''%s'' (%s, %.0f us, %.1f MHz, PRF %.1f kHz, %d pulses):\n', m.name, wf.type, ...
            wf.tau*1e6, wf.B/1e6, wf.PRF/1e3, wf.M);
        if p.radar.blanking
            blind = sprintf('blind range %.2f km', wf.R_blind/1e3);
        else
            blind = sprintf('no blind range (full duplex, leakage %g dB)', p.radar.leakage_dB);
        end
        fprintf('  range resolution %.1f m, %s, unambiguous range %.1f km\n', ...
            wf.range_res, blind, wf.R_amb/1e3);
        fprintf('  velocity resolution %.2f m/s, unambiguous +/- %.1f m/s, duty %.1f%%, dwell %.1f ms\n', ...
            wf.v_res, wf.v_unamb, 100*wf.duty, wf.duration*1e3);
        fprintf('  processing gain %.1f dB, CFAR %s threshold %.1f dB (Pfa %.0e)\n', m.Gp_dB, ...
            p.proc.cfar.type, m.cfar_alpha_dB, p.proc.cfar.pfa);
        fprintf('  Swerling 1 detection range (km):\n         ');
        fprintf('  Pd %.2f (SNR %.1f dB)', [o.pd; m.snr_req_dB]);
        fprintf('\n');
        for r = 1:numel(o.rcs)
            fprintf('  %6.3g m^2', o.rcs(r));
            for j = 1:numel(o.pd)
                mark = ' ';
                if m.R_det(r,j) > wf.R_amb
                    mark = '*';
                end
                fprintf('  %21.1f%s', m.R_det(r,j)/1e3, mark);
            end
            fprintf('\n');
        end
        if any(m.R_det(:) > wf.R_amb)
            fprintf('  * beyond the %.1f km unambiguous range: detected, but at a folded range\n', wf.R_amb/1e3);
        end
    end
    fprintf('\nSearch: %d beams, scan %.0f ms with no tracks; %d-beam segments of %.1f ms; %.1f dwells/s\n', ...
        perf.beams, perf.scan_time*1e3, p.sched.beams_per_segment, perf.frame_time*1e3, perf.dwell_rate);

    if o.plot
        wf = perf.modes(1).wf;
        R = linspace(max(wf.R_blind, 1e3), 1.2*wf.R_amb, 400);
        figure('Name', 'Performance');
        cols = lines(numel(o.rcs));
        hold on;
        for r = 1:numel(o.rcs)
            snr = hw.snr_const * o.rcs(r) * util.undb(perf.modes(1).Gp_dB) ./ (util.undb(o.perf_loss_dB) * R.^4);
            plot(R/1e3, util.db(snr), 'Color', cols(r,:), 'LineWidth', 1.5, ...
                'DisplayName', sprintf('%.1f m^2', o.rcs(r)));
        end
        for j = 1:numel(o.pd)
            yline(perf.modes(1).snr_req_dB(j), '--', sprintf('P_d = %.2f (Swerling 1)', o.pd(j)), ...
                'HandleVisibility', 'off');
        end
        xline(wf.R_amb/1e3, ':', 'unambiguous range', 'HandleVisibility', 'off', 'LabelVerticalAlignment', 'middle');
        grid on;
        xlabel('Range (km)');
        ylabel('SNR in range-Doppler cell (dB)');
        title(sprintf('%s: mode ''%s'', %.1f dB extra losses', scn.name, perf.modes(1).name, o.perf_loss_dB), ...
            'Interpreter', 'none');
        legend('Location', 'southwest');
        ylim([0 60]);
    end
end
