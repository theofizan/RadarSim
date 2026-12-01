function fa = falseAlarmRate(p, cubes, varargin)
%FALSEALARMRATE Empty-scene false alarms of the processor on recorded or simulated dwells.
%   fa = metrics.falseAlarmRate(p, cubes)
%   fa = metrics.falseAlarmRate(p, cubes, 'calibration', cal_cubes)
%     p       parameters (config.build); the processor and waveforms are built from them
%     cubes   cell array of target-free dwells: frontend.loadRecording on field data, or
%             frontend.Recorder cubes from the simulation
%   Every dwell goes through the full processor (CFAR, peaks, sidelobe blanking), so this is
%   the rate the tracker sees. Returns
%     dwells, dets, dets_per_dwell
%     cells          CFAR-tested cells per dwell (outside the notch, inside the window)
%     pfa            dets / (dwells x cells), with its 95% Poisson interval pfa_ci
%     pfa_design     p.proc.cfar.pfa
%     pass           pfa within [0.5, 2] x design (docs/field_validation.md, test 4)
%     noise_rise_dB  per dwell, against the calibration dwells if given
    o = struct('calibration', {{}});
    for i = 1:2:numel(varargin)
        o.(varargin{i}) = varargin{i+1};
    end
    hw = config.derive(p);
    wfm = waveform.WaveformManager(p, hw);
    proc = sigproc.SignalProcessor(p, hw);
    for k = 1:numel(o.calibration)
        c = o.calibration{k};
        proc.calibrate(c, wfm.get(c.dwell.mode));
    end
    n = numel(cubes);
    dets = 0;
    rise = zeros(1, n);
    cells = 0;
    for k = 1:n
        wf = wfm.get(cubes{k}.dwell.mode);
        out = proc.process(cubes{k}, wf);
        dets = dets + numel(out.dets);
        rise(k) = out.noise_rise_dB;
        if k == 1
            prm = proc.params(wf);
            [~, L] = sigproc.cfarWindow(p.proc.cfar, wf.cfar_step);
            rows = max(0, wf.num_samples - L - (prm.blind + L));
            cells = rows * sum(~prm.notch);
        end
    end
    fa.dwells = n;
    fa.dets = dets;
    fa.dets_per_dwell = dets / n;
    fa.cells = cells;
    fa.pfa = dets / (n * cells);
    % exact Poisson 95% interval on the count (chi-square quantiles via gammaincinv)
    lo = 0;
    if dets > 0
        lo = gammaincinv(0.025, dets);
    end
    hi = gammaincinv(0.975, dets + 1);
    fa.pfa_ci = [lo hi] / (n * cells);
    fa.pfa_design = p.proc.cfar.pfa;
    fa.pass = fa.pfa >= 0.5*fa.pfa_design && fa.pfa <= 2*fa.pfa_design;
    fa.noise_rise_dB = rise;
end
