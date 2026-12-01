function out = export_golden(scn, out, varargin)
%EXPORT_GOLDEN Golden test vectors for the C++ port, block by block (docs/cpp_port.md).
%   export_golden                      campus scenario -> cpp/test/golden/campus
%   export_golden(scn, out, 'duration', 10, 'dsp_dwells', 2, 'path', value, ...)
%
%   Runs the MATLAB radar on the scenario and writes what each block of the C++ chain must
%   reproduce, in .npy (util.writeNpy, row-major, 0-based indices) and key-value text
%   (config.toText):
%
%     radar.cfg            every parameter plus the derived hardware: the C++ configuration
%     design_<mode>.cfg    waveform design numbers (sizes, steps, psl, CFAR alpha, ...)
%     wf_<mode>_{tx,ref,H,vel}.npy   transmit pulse, matched filter reference, its FFT, Doppler axis
%     cfar_alpha.cfg       threshold multiplier of every CFAR type for this window
%     search_az.npy        search raster (deg)
%     calibration.cfg      noise-only median map power per mode, in ADC codes^2
%   per DSP dwell k (IQ -> range-Doppler map -> detections):
%     dwell<k>.cfg         dwell request, map median, strobe bearing, noise rise
%     dwell<k>_sum.npy, dwell<k>_del.npy   int16 (pulses, samples, 2): the ADC codes, I and Q
%     dwell<k>_P.npy       float32 (range, Doppler) power map, fftshifted Doppler
%     dwell<k>_cfar.npy    int32 (n, 2) [range Doppler] bins of the CFAR local peaks, before
%                          sidelobe blanking
%     dwell<k>_dets.npy    float64 (n, 9) [rbin dbin R vel snr az t delta ratio]
%   per search segment s (detections -> beam merge -> tracks), 0-based s:
%     seg_beams.npy        float64 (S, beams) beam azimuths
%     seg_raw.npy          float64 (n, 10) [s R vel snr az t rbin dbin beam_az dwell_id], the
%                          processor's detections in dwell order
%     seg_merged.npy       same columns, after sigproc.mergeBeams
%     seg_tracks.npy       float64 (n, 29) [s id t hits misses confirmed t_confirmed x(4)
%                          P(16, row-major) mu(2)], every active track after the frame's
%                          update and prune (mu NaN for the 'cv' filter)
%
%   The DSP dwells are taken from the run (the first ones after 3 s with at least two
%   detections, in different beams) and re-processed from their integer ADC codes, which is
%   exactly what the radio delivers; needs radar.adc_bits (campus_sdr has 12). Segments
%   replay only when the frames have no track dwells (revisit 'none', track while scan), as in
%   the campus preset; otherwise only the DSP vectors are written.
%
%   cpp/test/*.cpp read these through cpp/test/golden.hpp; rerun this after changing the
%   MATLAB blocks or the campus parameters, then rebuild the C++ tests.
    if nargin < 1 || isempty(scn)
        scn = 'campus';
    end
    root = fileparts(fileparts(mfilename('fullpath')));
    name = scn;
    if isstruct(scn)
        name = scn.name;
    end
    if nargin < 2 || isempty(out)
        out = fullfile(root, 'cpp', 'test', 'golden', name);
    end
    o = struct('duration', 10, 'dsp_dwells', 2);
    keep = true(size(varargin));
    for i = 1:2:numel(varargin)
        if isfield(o, varargin{i})
            o.(varargin{i}) = varargin{i+1};
            keep([i i+1]) = false;
        end
    end

    [p, scn] = config.build(scn, 'sim.duration', o.duration, varargin{keep});
    if isempty(p.radar.adc_bits)
        error('export_golden:adc', 'Set radar.adc_bits: the golden IQ is the integer ADC codes.');
    end
    if ~isempty(p.sim.seed)
        rng(p.sim.seed);
    end
    hw = config.derive(p);
    ctrl = RadarController(p, hw);
    world = scene.Scene(p, scn, hw, ctrl.wfm.minRangeRes());
    rec = frontend.Recorder(world);
    if ~exist(out, 'dir')
        mkdir(out);
    end
    lsb = 2*hw.adc_fs / 2^hw.adc_bits;    % ADC step in simulation units (noise rms = 1)

    % configuration and waveform design
    config.toText(p, fullfile(out, 'radar.cfg'), hw);
    names = ctrl.wfm.modeNames();
    for k = 1:numel(names)
        wf = ctrl.wfm.get(names{k});
        d = struct('name', wf.name, 'type', wf.type, 'taper', wf.taper, 'M', wf.M, ...
            'num_samples', wf.num_samples, 'num_tx', wf.num_tx, 'Nfft', wf.Nfft, ...
            'cfar_step', wf.cfar_step, 'psl', wf.psl, 'pc_gain', wf.pc_gain, 'PRI', wf.PRI, ...
            'duration', wf.duration, 'dR', wf.dR, 'R_amb', wf.R_amb, 'R_max', wf.R_max, ...
            'R_blind', wf.R_blind, 'v_unamb', wf.v_unamb, 'v_res', wf.v_res, ...
            'alpha', ctrl.proc.alpha(wf));
        config.toText(d, fullfile(out, sprintf('design_%s.cfg', wf.name)));
        util.writeNpy(fullfile(out, sprintf('wf_%s_tx.npy', wf.name)), wf.tx, 'c16');
        util.writeNpy(fullfile(out, sprintf('wf_%s_ref.npy', wf.name)), wf.ref, 'c16');
        util.writeNpy(fullfile(out, sprintf('wf_%s_H.npy', wf.name)), wf.H, 'c16');
        util.writeNpy(fullfile(out, sprintf('wf_%s_vel.npy', wf.name)), wf.vel, 'f8');
    end
    wf = ctrl.wfm.forDwell('search');
    a = struct();
    for t = {'CA', 'GOCA', 'SOCA', 'OS'}
        c = p.proc.cfar;
        c.type = t{1};
        a.(t{1}) = sigproc.cfarAlpha(c, wf.cfar_step, wf.M, p.proc.mti);
    end
    config.toText(a, fullfile(out, 'cfar_alpha.cfg'));
    util.writeNpy(fullfile(out, 'search_az.npy'), ctrl.sched.search_az, 'f8');

    ctrl.calibrate(rec);
    rec.clear();
    cal = struct();
    for k = 1:numel(names)
        cal.(names{k}) = ctrl.proc.cal.(names{k}) / lsb^2;
    end
    config.toText(cal, fullfile(out, 'calibration.cfg'));

    % run, keeping the segment records and a few IQ cubes
    t = 0;
    seg = 0;
    beams = zeros(0, p.sched.beams_per_segment);
    raw = zeros(0, 10);
    merged = zeros(0, 10);
    trks = zeros(0, 29);
    replayable = true;
    ndsp = 0;
    dsp_az = [];
    while t < p.sim.duration
        [frame, t] = ctrl.runFrame(rec, t);
        cubes = rec.cubes;
        rec.clear();
        types = {frame.dwells.dwell};
        types = cellfun(@(dw) dw.type, types, 'UniformOutput', false);
        search = strcmp(types, 'search');
        replayable = replayable && all(search);
        for j = find(search)
            r = frame.dwells(j);
            if ndsp < o.dsp_dwells && r.dwell.t0 >= 3 && numel(r.dets) >= 2 && ~any(dsp_az == r.dwell.az)
                ndsp = ndsp + 1;
                dsp_az(end+1) = r.dwell.az; %#ok<AGROW>
                writeDwell(out, ndsp, cubes{j}, ctrl, lsb);
            end
        end
        az = arrayfun(@(r) r.dwell.az, frame.dwells(search));
        beams(seg+1, 1:numel(az)) = az;
        for j = find(search)
            raw = [raw; detRows(seg, frame.dwells(j).dets)]; %#ok<AGROW>
        end
        merged = [merged; detRows(seg, frame.search_dets)]; %#ok<AGROW>
        trks = [trks; trackRows(seg, ctrl.tm.tracks)]; %#ok<AGROW>
        seg = seg + 1;
    end
    if replayable
        util.writeNpy(fullfile(out, 'seg_beams.npy'), beams, 'f8');
        util.writeNpy(fullfile(out, 'seg_raw.npy'), raw, 'f8');
        util.writeNpy(fullfile(out, 'seg_merged.npy'), merged, 'f8');
        util.writeNpy(fullfile(out, 'seg_tracks.npy'), trks, 'f8');
    end
    fprintf('Golden vectors for ''%s'' in %s\n  %d DSP dwells, %d segments, %d raw / %d merged detections, %d track rows%s\n', ...
        name, out, ndsp, seg, size(raw, 1), size(merged, 1), size(trks, 1), ...
        repmat(' (segments not written: frames have track dwells)', 1, ~replayable));
end

function writeDwell(out, k, cube, ctrl, lsb)
    % re-process one dwell from its integer ADC codes, keeping every block's output
    dw = cube.dwell;
    wf = ctrl.wfm.get(dw.mode);
    Sq = round(cube.sum / lsb);
    Dq = round(cube.del / lsb);
    iq = @(X) int16(cat(3, real(X), imag(X)));
    util.writeNpy(fullfile(out, sprintf('dwell%d_sum.npy', k)), iq(Sq));
    util.writeNpy(fullfile(out, sprintf('dwell%d_del.npy', k)), iq(Dq));

    prm = ctrl.proc.params(wf);
    [~, ~, ~, ~, ~, P, med, strobe] = sigproc.processDwell(Sq, Dq, prm);
    [ri, di] = sigproc.cfar2d(P, prm.cfar, prm.alpha, prm.step, prm.blind, prm.notch);
    res = ctrl.proc.process(struct('sum', Sq, 'del', Dq, 'aux', [], 'dwell', dw), wf);
    d = res.dets;
    n = numel(d);
    dets = zeros(n, 9);
    if n > 0
        % delta and ratio back from R and az (the processor does not return them)
        cal = ctrl.hw.ant.cal;
        bw = interp1(cal(:,1), cal(:,2), dw.az, 'linear', 'extrap');
        km = interp1(cal(:,1), cal(:,3), dw.az, 'linear', 'extrap');
        dets = [[d.rbin]'-1, [d.dbin]'-1, [d.R]', [d.vel]', [d.snr]', [d.az]', [d.t]', ...
            [d.R]'/wf.dR - ([d.rbin]'-1), ([d.az]' - dw.az) * km / bw];
    end
    util.writeNpy(fullfile(out, sprintf('dwell%d_P.npy', k)), P, 'f4');
    util.writeNpy(fullfile(out, sprintf('dwell%d_cfar.npy', k)), [ri(:) di(:)] - 1, 'i4');
    util.writeNpy(fullfile(out, sprintf('dwell%d_dets.npy', k)), dets, 'f8');
    cal_codes = ctrl.proc.cal.(wf.name) / lsb^2;
    m = struct('id', dw.id, 'type', dw.type, 'az', dw.az, 't0', dw.t0, 'mode', dw.mode, ...
        'freq_offset', dw.freq_offset, 'track_id', dw.track_id, 'duration', dw.duration, ...
        'median', med, 'strobe_az', res.strobe_az, 'strobe_ratio', strobe, ...
        'noise_rise_dB', util.db(med / cal_codes), 'num_dets', n, 'P_max', max(P(:)));
    config.toText(m, fullfile(out, sprintf('dwell%d.cfg', k)));
end

function rows = detRows(seg, d)
    rows = zeros(numel(d), 10);
    if ~isempty(d)
        rows = [repmat(seg, numel(d), 1), [d.R]', [d.vel]', [d.snr]', [d.az]', [d.t]', ...
            [d.rbin]'-1, [d.dbin]'-1, [d.beam_az]', [d.dwell_id]'];
    end
end

function rows = trackRows(seg, tr)
    rows = zeros(numel(tr), 29);
    for k = 1:numel(tr)
        mu = [NaN NaN];
        if ~isempty(tr(k).imm)
            mu = tr(k).imm.mu(:)';
        end
        Pt = tr(k).P.';
        rows(k,:) = [seg, tr(k).id, tr(k).t, tr(k).hits, tr(k).misses, tr(k).confirmed, ...
            tr(k).t_confirmed, tr(k).x(:)', Pt(:)', mu];
    end
end
