% a struct 'cfg' in the workspace overrides the options below (see sea_state_sweep.m)
if ~exist('cfg', 'var')
    close all; clear; clc;
end

%% Simple Search and Track Radar Simulator
%% Nicolas Sayed
% Pulse Doppler radar that scans for targets, starts tracks on what it finds,
% and then revisits each confirmed track with dedicated track dwells.
% Each dwell: pulse compression -> (MTI) -> Doppler FFT -> 2D CFAR -> sidelobe blanking -> monopulse angle
% Tracker: constant velocity Kalman filter in x/y
% Sea clutter: NRL or GIT mean reflectivity, K-distributed amplitude (gamma texture x
% Gaussian speckle), Gaussian Doppler spectrum, all set by the Douglas sea state

%% Options
waveform = 'LFM+phase';   % 'LFM', 'phase', 'LFM+phase', or 'stepped LFM'
phase_code = 'P4';        % code for 'phase' mode: 'P4' or 'Barker13'
num_chips = 16;           % 'LFM+phase': LFM sub-chirp chips with P4 stepped phase between them
step_mult = [1 2];        % 'stepped LFM': each step sweeps 0 -> step*f, f = B/max(step_mult)
sim_time = 15;            % s
live_plot = true;
make_plots = true;
seed = 1;

% sea clutter
sea_state = 3;            % Douglas sea state 0-6, [] for no clutter (thermal noise only)
radar_height = 20;        % m above the sea, ~20 for a ship mast, ~3000 for an aircraft
pol = 'HH';               % 'HH' or 'VV'
sigma0_model = 'NRL';     % 'NRL' (0.1-60 deg grazing) or 'GIT' (0.1-10 deg grazing)
wind_az = 0;              % azimuth the wind and swell come from (deg)
multipath = false;        % four-ray sea surface lobing on targets (uses target altitude)
clutter_diag = true;      % clutter-only dwells for CNR / amplitude statistics plots
diag_az = -35;            % beam for the clutter range-Doppler map (deg)

% processing
mti = 'none';             % 'none', '2pulse' or '3pulse' canceller before the Doppler FFT
notch_v = 0;              % no detections within +/- this closing velocity (m/s), 0 = off
cfar_type = 'CA';         % 'CA', 'GOCA', 'SOCA' or 'OS'
pfa_test_dwells = 0;      % > 0: no-target dwells to measure the empirical Pfa of each CFAR type
pfa_test_cfar = {'CA', 'GOCA', 'SOCA', 'OS'};

% spot noise jammer
jam.on = false;
jam.type = 'SSJ';         % 'SSJ' self screening (rides on a target) or 'SOJ' stand-off
jam.target = 2;           % SSJ: which target carries the jammer
jam.pos = [0; 45e3];      % SOJ: x, y position (m)
jam.JNR_dB = 40;          % jam/noise density in its band at 20 km, radar mainlobe
jam.Bj = 5e6;             % spot bandwidth (Hz)
jam.fj = 0;               % spot center relative to the radar center frequency (Hz)
agile_channels = 1;       % ECCM: > 1 hops the radar each dwell over this many channels
agile_step = 10e6;        % channel spacing (Hz)
slc = false;              % ECCM: sidelobe canceller with one auxiliary omni channel
slc_aux_dB = -20;         % auxiliary antenna gain relative to the mainlobe peak (one-way)
hoj = false;              % ECCM: home-on-jam, angle-only track on the jam strobe
hoj_thr_dB = 10;          % noise floor rise that counts as a jammed beam

if exist('cfg', 'var')
    for cfg_f = fieldnames(cfg)'
        eval([cfg_f{1} ' = cfg.(cfg_f{1});']);
    end
end
rng(seed);

%% Radar params
radar.c = 3e8;
radar.fc = 3e9; % Hz
radar.lambda = radar.c / radar.fc;
radar.B = 5e6; % Hz
radar.tau = 20e-6; % s
radar.fs = 2.5 * radar.B; % complex samples, room for the 0 to B stepped LFM
radar.PRF = 5e3; % Hz
radar.PRI = 1 / radar.PRF;
radar.num_samples = round(radar.PRI * radar.fs);
radar.dR = radar.c / (2 * radar.fs); % m per range bin
radar.R_max = radar.num_samples * radar.dR;
radar.waveform = waveform;
radar.phase_code = phase_code;
radar.num_chips = num_chips;
radar.step_mult = step_mult;
radar.thermal = 1; % receiver noise on/off (0 for clutter-only diagnostics)
radar.mti = mti;
radar.notch_v = notch_v;
radar.cfar_type = cfar_type;
radar.multipath = multipath;

radar.beamwidth = 3; % deg
radar.sidelobe = 10^(-30/10); % antenna sidelobe level, one-way power
radar.km = 1.6; % monopulse slope
radar.SNR_ref = 10^(-5/10); % single pulse SNR per sample for 1 m^2 at R_ref, beam center
radar.R_ref = 20e3; % m

radar.Pfa = 1e-6;
radar.cfar_guard = [2 1]; % [range doppler]
radar.cfar_ref = [8 2];

% matched filter, Hamming taper only for LFM (it makes the phase codes worse)
num_tx = round(radar.tau * radar.fs);
radar.num_tx = num_tx;
tx = makeWaveform((0:num_tx-1) / radar.fs, radar);
ref = tx;
if strcmp(waveform, 'LFM')
    ref = tx .* (0.54 - 0.46*cos(2*pi*(0:num_tx-1)/(num_tx-1)));
end
radar.Nfft = 2^nextpow2(radar.num_samples + num_tx);
radar.H = conj(fft(ref, radar.Nfft));
% peak sidelobe for the sidelobe blanker, worst case over fractional sample delays
radar.psl = 0;
for d = 0:0.1:0.9
    tx_d = makeWaveform((0:num_tx) / radar.fs - d/radar.fs, radar);
    radar.psl = max(radar.psl, peakSidelobe(tx_d, ref));
end
radar.psl_dop = 10^(-40/10); % Hamming Doppler window

% noise out of the matched filter is correlated over the filter's autocorrelation,
% so space the CFAR reference cells far enough apart to be ~independent
rr = abs(conv(ref, conj(fliplr(ref))));
rr = rr(num_tx:end) / rr(num_tx);
radar.cfar_step = find(rr < 0.2, 1) - 1;
radar.cfar_alpha = cfarAlpha(radar);

% for the clutter: transmit spectrum, |ambiguity|^2 at zero Doppler, filter noise gain
radar.TX = fft(tx, radar.Nfft);
radar.acf2 = abs(conv(tx, conj(fliplr(ref)))).^2;
radar.ref_energy = sum(abs(ref).^2);

% sea surface and clutter model
radar.sea = seaSetup(sea_state, radar_height, pol, sigma0_model, wind_az, radar);

% jammer band in the receiver
jam.JNR = 10^(jam.JNR_dB/10);
f_rx = (0:radar.num_samples-1) * radar.fs / radar.num_samples;
f_rx(f_rx >= radar.fs/2) = f_rx(f_rx >= radar.fs/2) - radar.fs;
jam.mask = abs(f_rx - jam.fj) <= jam.Bj/2;
radar.jam = jam;
radar.f_rx = f_rx;
radar.agile_n = agile_channels;
radar.agile_step = agile_step;
radar.slc = slc;
radar.slc_gain = 10^(slc_aux_dB/10);

% thermal noise floor (no jamming, no clutter), to measure how much the jammer and clutter raise it
no_targets = struct('pos0', {}, 'vel', {}, 'rcs', {}, 'alt', {});
r0 = radar;
r0.jam.on = false;
r0.sea.on = false;
[~, P0] = runDwell(0, 0, no_targets, r0, 32);
radar.noise_median = median(P0(:));

% scheduler
search_az = -45:radar.beamwidth:45; % deg
beams_per_segment = 8; % search beams between each round of track dwells
M_search = 32; % pulses per search dwell
M_track = 32; % pulses per track dwell
max_track_az = 60; % deg

% tracker
tp.q = 3; % m/s^2
tp.sigma_R = 10; % m
tp.gate = 13.8; % chi-square 2 dof, 99.9%
tp.confirm_hits = 3;
tp.max_miss_tent = 2;
tp.max_miss_conf = 3;

%% Targets
% range (m), azimuth (deg), vx (m/s), vy (m/s), RCS (m^2), altitude (m)
% radar at the origin looking along +y, azimuth measured from +y toward +x
% (kinematics stay in the range/azimuth plane, altitude is only used for multipath)
tgt_list = [
    14e3  -20   26   -75   2    500
    18e3   10  100     0   3   1000
    25e3   30   20    35   5   3000
     9e3  -35   30    40   0.5  100
    22e3   -5   10  -110   1    300
];
if exist('cfg', 'var') && isfield(cfg, 'tgt_list')
    tgt_list = cfg.tgt_list;
end
targets = no_targets;
for k = 1:size(tgt_list, 1)
    targets(k).pos0 = tgt_list(k,1) * [sind(tgt_list(k,2)); cosd(tgt_list(k,2))];
    targets(k).vel = tgt_list(k,3:4)';
    targets(k).rcs = tgt_list(k,5);
    targets(k).alt = tgt_list(k,6);
end
num_targets = numel(targets);

fprintf('Waveform: %s', waveform);
if strcmp(waveform, 'phase'), fprintf(' (%s)', phase_code); end
if strcmp(waveform, 'LFM+phase'), fprintf(' (%d P4 stepped phase chips)', num_chips); end
if strcmp(waveform, 'stepped LFM'), fprintf(' (steps 0 -> %s f)', mat2str(step_mult)); end
fprintf('\nRange resolution ~ %.0f m, unambiguous range %.1f km\n', radar.c/(2*radar.B), radar.R_max/1e3);
fprintf('Unambiguous velocity +/- %.0f m/s, velocity resolution %.1f m/s\n', ...
    radar.PRF*radar.lambda/4, radar.lambda/(2*M_search*radar.PRI));
fprintf('Range peak sidelobe level %.1f dB\n', 10*log10(radar.psl));

R_bt = NaN;
if jam.on
    fprintf('Jammer: %s, J/N %.0f dB at 20 km, %.1f MHz spot at %+.1f MHz\n', ...
        jam.type, jam.JNR_dB, jam.Bj/1e6, jam.fj/1e6);
    % fraction of the radar waveform spectrum the spot covers
    TX = abs(fft(tx, radar.num_samples)).^2;
    fprintf('Spot covers %.0f%% of the waveform energy\n', 100*sum(TX(jam.mask))/sum(TX));
    if strcmp(jam.type, 'SSJ')
        % burn through: S/(N+J) after processing reaches 13 dB
        Gp = num_tx * M_search * 0.73; % pulse compression x Doppler, Hamming window loss
        if strcmp(waveform, 'LFM')
            Gp = Gp * 0.73; % range taper loss
        end
        jr = jam.JNR * sum(TX(jam.mask))/sum(TX);
        R_bt = radar.R_ref * sqrt(radar.SNR_ref * targets(jam.target).rcs * Gp / (jr * 10^(13/10)));
        fprintf('Burn-through range on target %d ~ %.1f km\n', jam.target, R_bt/1e3);
    end
end

sea = radar.sea;
fprintf('CFAR: %s, MTI: %s', cfar_type, mti);
if notch_v > 0, fprintf(', notch +/- %.1f m/s', notch_v); end
fprintf('\n');
if sea.on
    fprintf('Sea state %d, %s %s model: wind %.1f m/s, H1/3 %.2f m, radar height %.0f m, horizon %.1f km\n', ...
        sea.ss, pol, sigma0_model, sea.U, sea.h_sig, sea.h, sea.R_hor/1e3);
    fprintf('Clutter Doppler: mean %.2f m/s looking upwind, spread %.2f m/s, %d range folds\n', ...
        sea.v0, sea.sigma_v, sea.folds);
    prof = clutterProfileTable(radar, [5e3 10e3 15e3 20e3]);
    fprintf('  Range(km)  Graze(deg)  sigma0(dB)  K shape  CNR(dB, 1 pulse after PC)\n');
    fprintf('  %8.0f  %10.2f  %10.1f  %7.2f  %8.1f\n', prof');
else
    fprintf('No sea clutter\n');
end

%% Empirical Pfa with no targets, same data through each CFAR type
pfa = [];
if pfa_test_dwells > 0
    pfa = pfaTest(radar, pfa_test_dwells, pfa_test_cfar, search_az, M_search);
    fprintf('\nEmpirical Pfa over %d no-target dwells (design %.0e):\n', pfa_test_dwells, radar.Pfa);
    for k = 1:numel(pfa.types)
        fprintf('  %-5s overall %.2e (%d / %d cells), clutter ridge %.2e (%d / %d cells)\n', pfa.types{k}, ...
            pfa.overall(k), pfa.counts(k,1), pfa.counts(k,2), pfa.clutter(k), pfa.counts(k,3), pfa.counts(k,4));
    end
end

%% Waveform comparison
if make_plots
wf_types = {'LFM', 'phase', 'LFM+phase', 'stepped LFM'};
step_str = strjoin(arrayfun(@(m) sprintf('0\\rightarrow%df', m), step_mult, 'UniformOutput', false), ', ');
step_str = strrep(step_str, '\rightarrow1f', '\rightarrowf');
wf_names = {'LFM', ['Phase (' phase_code ')'], sprintf('LFM + Stepped Phase (%d chips)', num_chips), ...
    ['Stepped LFM (' step_str ')']};
t_tx = (0:num_tx-1) / radar.fs;
figure('Position', [30 30 1500 950]);
for k = 1:numel(wf_types)
    r = radar;
    r.waveform = wf_types{k};
    s = makeWaveform(t_tx, r);
    mf = s;
    if strcmp(wf_types{k}, 'LFM')
        mf = s .* (0.54 - 0.46*cos(2*pi*(0:num_tx-1)/(num_tx-1)));
    end
    ac = abs(conv(s, conj(fliplr(mf))));
    lag = (-(num_tx-1):num_tx-1) * radar.dR;

    subplot(4, 4, k);
    plot(t_tx*1e6, real(s));
    hold on;
    plot(t_tx*1e6, imag(s));
    grid on;
    xlabel('Time (\mus)');
    ylabel('Amplitude');
    title(wf_names{k});
    legend('I', 'Q', 'Location', 'southeast');
    ylim([-1.3 1.3]);

    subplot(4, 4, k+4);
    plot(t_tx*1e6, unwrap(angle(s)));
    grid on;
    xlabel('Time (\mus)');
    ylabel('Phase (rad)');
    title('Unwrapped Phase');

    subplot(4, 4, k+8);
    win_len = 24;
    if strcmp(wf_types{k}, 'LFM+phase')
        win_len = 8; % chips are short, need a short window to see the sub-chirps
    end
    [Sg, f_sg, t_sg] = simpleSpectrogram(s, radar.fs, win_len, 1, 256);
    imagesc(t_sg*1e6, f_sg/1e6, 20*log10(abs(Sg)/max(abs(Sg(:)))));
    axis xy;
    clim([-40 0]);
    xlim([t_tx(1) t_tx(end)]*1e6);
    xlabel('Time (\mus)');
    ylabel('Frequency (MHz)');
    title('Spectrogram (dB)');

    subplot(4, 4, k+12);
    plot(lag, 20*log10(ac/max(ac)));
    grid on;
    xlabel('Range Offset (m)');
    ylabel('Matched Filter Output (dB)');
    if strcmp(wf_types{k}, 'LFM')
        title('Matched Filter Output (Hamming taper)');
    else
        title('Matched Filter Output');
    end
    xlim([-1000 1000]);
    ylim([-50 0]);
end
sgtitle('Waveform Options');
end

%% Sea clutter diagnostics: clutter-only dwells
dg = [];
if sea.on && clutter_diag
    rc = radar;
    rc.thermal = 0;
    rc.jam.on = false;
    n_diag = 40;
    win_rows = num_tx + 10 + (0:round(2e3/radar.dR)); % 2 km window just past the blanked region
    dg.R = (0:radar.num_samples-1) * radar.dR;
    dg.cnr_emp = zeros(1, radar.num_samples);
    dg.cnr_ana = zeros(1, radar.num_samples);
    dg.nu_model = 0;
    zc = []; % scatterer (resolution cell) amplitudes, what the K model describes
    zs = []; % after pulse compression, what the detector sees (range sidelobes mix in other cells)
    for i = 1:n_diag
        az = search_az(mod(i-1, numel(search_az)) + 1);
        [cs, ~, a1, pm] = seaClutter(az, (i-1)*0.25, rc, M_search); % 0.25 s apart so the texture moves
        Y = pulseCompress(cs, rc);
        c = clutterCNR(rc, az);
        [~, nu] = clutterProfile(rc, az);
        dg.cnr_emp = dg.cnr_emp + mean(abs(Y).^2, 1) / radar.ref_energy / n_diag;
        dg.cnr_ana = dg.cnr_ana + c / n_diag;
        dg.nu_model = dg.nu_model + mean(nu(1, win_rows)) / n_diag;
        zc = [zc abs(a1(win_rows)) ./ sqrt(pm(win_rows))];
        zs = [zs abs(Y(1, win_rows)) ./ sqrt(c(win_rows) * radar.ref_energy)];
    end
    % amplitude histograms (unit mean power) vs Rayleigh and K, K shape also fit by moments:
    % <z^4>/<z^2>^2 = 2 (1 + 1/nu)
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
    dg.pdf_k_model = kPdf(dg.z, dg.nu_model);
    dg.pdf_k_fit = kPdf(dg.z, dg.nu_fit);
    dg.n_samples = numel(zs);

    % range-Doppler map with targets and clutter
    [~, Pm] = runDwell(diag_az, 1, targets, radar, M_search);
    dg.rd = 10*log10(Pm / radar.noise_median);
    dg.rd_vel = velAxis(M_search, radar);
    dg.rd_az = diag_az;
    dg.prof = clutterProfileTable(radar, 2e3:1e3:radar.R_max);
    fprintf(['Clutter amplitude over %.1f-%.1f km: K shape model %.2f, moment fit per cell %.2f, ' ...
        'after pulse compression %.2f (%d samples)\n'], dg.z_window/1e3, dg.nu_model, dg.nu_fit_cell, ...
        dg.nu_fit, dg.n_samples);

    if make_plots
        figure('Position', [60 60 1300 800]);
        subplot(2, 2, 1);
        plot(dg.R/1e3, 10*log10(dg.cnr_ana), 'LineWidth', 1.5);
        hold on;
        plot(dg.R/1e3, 10*log10(dg.cnr_emp), '.', 'MarkerSize', 4);
        grid on;
        xlim([radar.num_tx*radar.dR radar.R_max]/1e3);
        xlabel('Range (km)');
        ylabel('CNR (dB)');
        title(sprintf('Clutter-to-Noise per Pulse after Compression, SS %d %s', sea.ss, pol));
        legend('Model', 'Simulated');

        subplot(2, 2, 2);
        semilogy(dg.z, dg.z_pdf_cell, 'k.', dg.z, dg.z_pdf, 'mo', 'MarkerSize', 5);
        hold on;
        semilogy(dg.z, dg.pdf_ray, 'b-', dg.z, dg.pdf_k_model, 'r-', dg.z, dg.pdf_k_fit, 'm--');
        grid on;
        ylim([1e-5 2]);
        xlabel('Amplitude / rms');
        ylabel('PDF');
        title(sprintf('Clutter Amplitude, %.1f-%.1f km', dg.z_window/1e3));
        legend('Simulated cell', 'After pulse compression', 'Rayleigh', ...
            sprintf('K, \\nu = %.2f (model)', dg.nu_model), sprintf('K, \\nu = %.2f (fit after PC)', dg.nu_fit));

        subplot(2, 2, 3);
        imagesc(dg.rd_vel, dg.R/1e3, dg.rd);
        axis xy;
        colorbar;
        clim([0 60]);
        xlabel('Closing Velocity (m/s)');
        ylabel('Range (km)');
        title(sprintf('Range-Doppler Map at %.0f deg (dB above noise)', diag_az));

        subplot(2, 2, 4);
        yyaxis left;
        plot(dg.prof(:,1)/1e3, dg.prof(:,3), 'LineWidth', 1.5);
        ylabel('\sigma_0 (dB)');
        yyaxis right;
        semilogy(dg.prof(:,1)/1e3, dg.prof(:,4), 'LineWidth', 1.5);
        ylabel('K Shape \nu');
        grid on;
        xlabel('Range (km)');
        title(sprintf('%s \\sigma_0 and Ward K Shape vs Range (beam at 0 deg)', sigma0_model));
    end
end

%% Simulation
tracks = struct('id', {}, 'x', {}, 'P', {}, 't', {}, 'hits', {}, 'misses', {}, 'confirmed', {}, 'hist', {});
dead_tracks = tracks;
next_id = 1;
det_log = zeros(0, 3); % t, x, y of search detections
strobe_log = zeros(0, 4); % t, beam az, noise floor rise (dB), monopulse angle (deg) for each search dwell
jt = []; % home-on-jam angle-only track: x = [az; az rate], P, t, misses
hoj_log = zeros(0, 3); % t, estimated jammer az, true jammer az
num_hoj_dwells = 0;
example = [];
t = 0;
beam = 1;
num_search_dwells = 0;
num_track_dwells = 0;
pd_hit = zeros(1, num_targets); % search dwells with the target inside the 3 dB beam that detected it
pd_opp = zeros(1, num_targets);
n_false_dets = 0; % search detections that match no target

if live_plot
    ppi_fig = figure('Position', [100 100 800 700]);
end

while t < sim_time
    % search segment
    seg_dets = [];
    seg_az = [];
    for b = 1:beams_per_segment
        az_point = search_az(beam);
        [dets, P, jam_dB, jam_az] = runDwell(az_point, t, targets, radar, M_search);
        strobe_log(end+1,:) = [t, az_point, jam_dB, jam_az];
        [hit, opp, nfd] = scoreDwell(dets, targets, az_point, t + M_search*radar.PRI/2, radar);
        pd_hit = pd_hit + hit;
        pd_opp = pd_opp + opp;
        n_false_dets = n_false_dets + nfd;
        % keep the dwell with the strongest detection to plot later
        if ~isempty(dets) && (isempty(example) || max([dets.snr]) > max([example.dets.snr]))
            example.P = P;
            example.dets = dets;
            example.az = az_point;
            example.M = M_search;
        end
        seg_dets = [seg_dets dets];
        seg_az(end+1) = az_point;
        t = t + M_search * radar.PRI;
        beam = mod(beam, numel(search_az)) + 1;
        num_search_dwells = num_search_dwells + 1;
    end
    seg_dets = mergeDetections(seg_dets, radar);
    for d = seg_dets
        det_log(end+1,:) = [d.t, d.R*sind(d.az), d.R*cosd(d.az)];
    end
    [tracks, next_id] = searchUpdate(tracks, seg_dets, seg_az, next_id, radar, tp);

    % track dwells on confirmed tracks
    for k = 1:numel(tracks)
        if ~tracks(k).confirmed
            continue
        end
        pred = kfPredict(tracks(k), t, tp.q);
        [~, az_pred] = xy2polar(pred.x(1), pred.x(3));
        if abs(az_pred) > max_track_az
            tracks(k).misses = tracks(k).misses + 1;
            continue
        end
        dets = runDwell(az_pred, t, targets, radar, M_track);
        tracks(k) = trackDwellUpdate(tracks(k), dets, radar, tp);
        t = t + M_track * radar.PRI;
        num_track_dwells = num_track_dwells + 1;
    end

    % home-on-jam: the strongest jammed beam of this segment (a strobe: > hoj_thr_dB and 6 dB
    % above the last scan's median) gives a monopulse bearing; an angle-only Kalman track
    % [az; az rate] then gets its own dwell each segment at the predicted bearing
    if hoj
        seg = strobe_log(end-beams_per_segment+1:end, :);
        recent = strobe_log(max(1, end-numel(search_az)+1):end, :);
        [pk, ip] = max(seg(:,3));
        z = [];
        if pk > hoj_thr_dB && pk - max(median(recent(:,3)), 0) > 6
            z = seg(ip,4);
        end
        if isempty(jt) && ~isempty(z)
            jt = struct('x', [z; 0], 'P', diag([1, 1]), 't', seg(ip,1), 'misses', 0);
        elseif ~isempty(jt)
            if ~isempty(z)
                jt = azUpdate(azPredict(jt, seg(ip,1)), z);
            end
            jt = azPredict(jt, t);
            [~, ~, jdB, jaz] = runDwell(jt.x(1), t, targets, radar, M_track);
            num_hoj_dwells = num_hoj_dwells + 1;
            if jdB > hoj_thr_dB && abs(jaz - jt.x(1)) < radar.beamwidth/2
                jt = azUpdate(jt, jaz);
                jt.misses = 0;
            else
                jt.misses = jt.misses + 1;
            end
            t = t + M_track * radar.PRI;
            if jt.misses >= 5
                jt = [];
            end
        end
        if ~isempty(jt)
            hoj_log(end+1,:) = [t, jt.x(1), jammerAz(radar, targets, t)];
        end
    end

    % delete tracks with too many misses
    dead = false(1, numel(tracks));
    for k = 1:numel(tracks)
        if tracks(k).confirmed
            dead(k) = tracks(k).misses >= tp.max_miss_conf;
        else
            dead(k) = tracks(k).misses >= tp.max_miss_tent;
        end
    end
    dead_tracks = [dead_tracks tracks(dead)];
    tracks(dead) = [];

    if live_plot && isvalid(ppi_fig)
        figure(ppi_fig);
        dead_conf = dead_tracks(arrayfun(@(trk) any(trk.hist(:,6)), dead_tracks));
        plotPPI(targets, [tracks dead_conf], det_log, t, search_az, radar, strobe_log);
        drawnow limitrate;
    end
end

all_tracks = [tracks dead_tracks];
fprintf('\nSimulated %.1f s: %d search dwells, %d track dwells\n', t, num_search_dwells, num_track_dwells);

%% Final plots
if make_plots
    figure('Position', [100 100 800 700]);
    dead_conf = dead_tracks(arrayfun(@(trk) any(trk.hist(:,6)), dead_tracks));
    plotPPI(targets, [tracks dead_conf], det_log, t, search_az, radar, strobe_log); % dropped false alarm tracks not shown
end

% range-Doppler map from one search dwell
if make_plots && ~isempty(example)
    vel_axis = velAxis(example.M, radar);
    range_axis = (0:radar.num_samples-1) * radar.dR;
    figure;
    imagesc(vel_axis, range_axis/1e3, 10*log10(example.P / median(example.P(:))));
    axis xy;
    colorbar;
    clim([0 50]);
    hold on;
    plot([example.dets.vel], [example.dets.R]/1e3, 'wo', 'MarkerSize', 10, 'LineWidth', 1.5);
    [~, i_max] = max([example.dets.snr]);
    ylim(example.dets(i_max).R/1e3 + [-2 2]); % zoom in around the strongest target
    xlabel('Closing Velocity (m/s)');
    ylabel('Range (km)');
    title(sprintf('Range-Doppler Map, Search Beam at %.0f deg (dB above noise)', example.az));
    legend('CFAR Detections');
end

% track errors vs truth
ever_confirmed = arrayfun(@(trk) any(trk.hist(:,6)), all_tracks);
conf_tracks = all_tracks(ever_confirmed);
if make_plots
    figure;
    hold on;
end
summary = zeros(0, 6);
for k = 1:numel(conf_tracks)
    h = conf_tracks(k).hist;
    h = h(h(:,6) == 1, :);
    err = zeros(size(h,1), 1);
    match = zeros(size(h,1), 1);
    vel_err = zeros(size(h,1), 1);
    for i = 1:size(h,1)
        d = zeros(1, num_targets);
        for j = 1:num_targets
            d(j) = norm(h(i,[2 4])' - targetPos(targets(j), h(i,1)));
        end
        [err(i), match(i)] = min(d);
        vel_err(i) = norm(h(i,[3 5])' - targets(match(i)).vel);
    end
    tgt = mode(match);
    if make_plots
        plot(h(:,1), err, '.-', 'DisplayName', sprintf('Track %d (target %d)', conf_tracks(k).id, tgt));
    end
    summary(end+1,:) = [conf_tracks(k).id, tgt, size(h,1), sqrt(mean(err.^2)), ...
        sqrt(mean(vel_err(round(end/2):end).^2)), h(1,1)];
end
if make_plots
    grid on;
    xlabel('Time (s)');
    ylabel('Position Error (m)');
    title('Confirmed Track Position Error vs Truth');
    if ~isempty(conf_tracks), legend('show'); end
end

results = array2table(summary, 'VariableNames', {'Track', 'Target', 'Updates', ...
    'RMS_pos_err_m', 'RMS_vel_err_m_s', 'Confirmed_at_s'});
fprintf('\n--- Confirmed Tracks ---\n');
disp(results);
false_conf = summary(:,4) > 500; % confirmed tracks that never sat on a target
fprintf('Targets tracked: %d of %d\n', numel(unique(summary(~false_conf,2))), num_targets);
fprintf('Confirmed false tracks (RMS error > 500 m): %d\n', sum(false_conf));
fprintf('Tentative tracks dropped (false alarms or lost): %d\n', sum(~ever_confirmed));
pd = pd_hit ./ max(pd_opp, 1);
fprintf('Search Pd per target (dwells in the 3 dB beam): %s\n', mat2str(round(100*pd)/100));
fprintf('False search detections per dwell: %.2f\n', n_false_dets / num_search_dwells);

% track coverage: fraction of time (after 2 s) each target has a confirmed track
% within 300 m that was updated in the last second
t_check = 2:0.25:t;
covered = false(num_targets, numel(t_check));
for k = 1:numel(conf_tracks)
    h = conf_tracks(k).hist;
    h = h(h(:,6) == 1, :);
    for j = 1:num_targets
        for i = 1:size(h,1)
            if norm(h(i,[2 4])' - targetPos(targets(j), h(i,1))) < 300
                covered(j, t_check >= h(i,1) & t_check < h(i,1) + 1) = true;
            end
        end
    end
end
coverage = mean(covered, 2) * 100;
fprintf('\nTrack coverage per target (%%): %s\n', mat2str(round(coverage')));
fprintf('Mean noise floor rise over search beams: %.1f dB (max %.1f dB)\n', ...
    mean(strobe_log(:,3)), max(strobe_log(:,3)));

% results for sea_state_sweep.m
out.sea_state = sea_state;
out.pol = pol;
out.cfar_type = cfar_type;
out.mti = mti;
out.pd = pd;
out.pd_opp = pd_opp;
out.coverage = coverage';
out.false_dets_per_dwell = n_false_dets / num_search_dwells;
out.false_conf_tracks = sum(false_conf);
out.dropped_tentative = sum(~ever_confirmed);
out.search_dwells = num_search_dwells;
out.track_dwells = num_track_dwells;
out.sim_time = t;
out.pfa = pfa;
out.diag = dg;
% jamming: noise floor rise, burn-through, and the strobe (peak rise beam in the last scan) vs truth
out.jam_rise_mean = mean(strobe_log(:,3));
out.jam_rise_max = max(strobe_log(:,3));
out.R_bt = R_bt;
out.last_scan = sortrows(strobe_log(end-numel(search_az)+1:end, 2:3));
out.strobe_err = NaN;
if jam.on
    if strcmp(jam.type, 'SSJ')
        [~, az_j] = xy2polar(targetPos(targets(jam.target), t));
    else
        [~, az_j] = xy2polar(jam.pos);
    end
    [~, i_pk] = max(out.last_scan(:,2));
    out.strobe_err = out.last_scan(i_pk,1) - az_j;
end
% home-on-jam: bearing error and fraction of time (after 2 s) with a jammer angle track within 1 deg
out.hoj_log = hoj_log;
out.hoj_dwells = num_hoj_dwells;
out.hoj_rms = NaN;
out.hoj_held = 0;
if ~isempty(hoj_log)
    e = hoj_log(:,2) - hoj_log(:,3);
    out.hoj_rms = sqrt(mean(e.^2));
    tc = 2:0.25:t;
    held = false(size(tc));
    for i = 1:size(hoj_log, 1)
        if abs(e(i)) < 1
            held(tc >= hoj_log(i,1) & tc < hoj_log(i,1) + 1) = true;
        end
    end
    out.hoj_held = mean(held) * 100;
    fprintf('Home-on-jam: %d dwells, bearing RMS error %.2f deg, angle track held %.0f%% of the time\n', ...
        num_hoj_dwells, out.hoj_rms, out.hoj_held);
end

if make_plots && jam.on
    figure;
    last = strobe_log(end-numel(search_az)+1:end, :);
    [~, order] = sort(last(:,2));
    stem(last(order,2), last(order,3), 'filled');
    grid on;
    xlabel('Beam Azimuth (deg)');
    ylabel('Noise Floor Rise (dB)');
    title(sprintf('Jamming vs Beam, Last Scan (%s, J/N %.0f dB)', jam.type, jam.JNR_dB));
end

%% Functions
function s = makeWaveform(t, radar)
    s = zeros(size(t));
    on = t >= 0 & t < radar.tau;
    tt = t(on);
    k = radar.B / radar.tau; % chirp rate
    switch radar.waveform
        case 'LFM'
            s(on) = exp(1j*pi*k*(tt - radar.tau/2).^2);
        case 'phase'
            s(on) = exp(1j*codePhase(tt, radar, radar.phase_code));
        case 'LFM+phase'
            % each chip is an LFM sub-chirp, chip phases step with a P4 code
            N = radar.num_chips;
            tc = radar.tau / N;
            tl = mod(tt, tc);
            s(on) = exp(1j*codePhase(tt, radar, 'P4', N)) .* exp(1j*pi*(radar.B/tc)*(tl - tc/2).^2);
        case 'stepped LFM'
            % step i sweeps 0 -> step_mult(i)*f, then jumps back to 0
            steps = radar.step_mult;
            f = radar.B / max(steps);
            Ts = radar.tau / numel(steps);
            n = min(floor(tt / Ts) + 1, numel(steps));
            tl = tt - (n-1)*Ts;
            phase_end = [0 cumsum(pi * steps * f * Ts)]; % keep phase continuous between steps
            s(on) = exp(1j*(pi*(steps(n)*f/Ts).*tl.^2 + phase_end(n)));
    end
end

function [S, f_axis, t_axis] = simpleSpectrogram(s, fs, win_len, hop, nfft)
    x = [zeros(1, win_len) s zeros(1, win_len)];
    w = 0.54 - 0.46*cos(2*pi*(0:win_len-1)/(win_len-1));
    starts = 1:hop:numel(x)-win_len+1;
    S = zeros(nfft, numel(starts));
    for i = 1:numel(starts)
        S(:,i) = fftshift(fft(x(starts(i):starts(i)+win_len-1) .* w, nfft));
    end
    f_axis = (-nfft/2:nfft/2-1) * fs / nfft;
    t_axis = (starts - 1 + win_len/2 - win_len) / fs;
end

function psl = peakSidelobe(tx, ref)
    % peak range sidelobe (power) of the matched filter output
    r = abs(conv(tx, conj(fliplr(ref)))).^2;
    r = r / max(r);
    [~, m] = max(r);
    lo = m;
    while lo > 1 && r(lo-1) < r(lo)
        lo = lo - 1;
    end
    hi = m;
    while hi < numel(r) && r(hi+1) < r(hi)
        hi = hi + 1;
    end
    r(lo:hi) = 0;
    psl = max(r);
end

function phi = codePhase(t, radar, code, N)
    switch code
        case 'P4'
            if nargin < 4
                N = round(radar.B * radar.tau); % chips, same bandwidth as the LFM
            end
            n = min(floor(t / (radar.tau/N)), N-1);
            phi = pi*n.^2/N - pi*n;
        case 'Barker13'
            b = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
            n = min(floor(t / (radar.tau/13)) + 1, 13);
            phi = pi * (b(n) < 0);
    end
end

function [dets, P, jam_dB, jam_az] = runDwell(az_point, t0, targets, radar, M)
    [sum_data, del_data] = dwellData(az_point, t0, targets, radar, M);
    S = processChannel(sum_data, radar);
    D = processChannel(del_data, radar);
    P = abs(S).^2;
    jam_dB = 0;
    if isfield(radar, 'noise_median')
        jam_dB = 10*log10(median(P(:)) / radar.noise_median); % noise floor rise
    end
    % monopulse on the whole map: when jamming dominates, this is the jammer's angle
    jam_az = az_point + real(sum(D(:) .* conj(S(:))) / sum(P(:))) * radar.beamwidth / radar.km;

    [ri, di, noise] = cfar2D(P, radar);
    [ri, di] = blankSidelobes(ri, di, P, radar);
    vel_axis = velAxis(M, radar);
    dets = struct('R', {}, 'vel', {}, 'snr', {}, 'az', {}, 't', {});
    for k = 1:numel(ri)
        r = ri(k);
        d = di(k);
        y1 = P(r-1,d); y2 = P(r,d); y3 = P(r+1,d);
        delta = 0.5*(y1 - y3) / (y1 - 2*y2 + y3); % parabolic range interpolation
        ratio = real(D(r,d) / S(r,d)); % monopulse

        dets(end+1).R = (r - 1 + delta) * radar.dR;
        dets(end).vel = vel_axis(d);
        dets(end).snr = P(r,d) / noise(r,d);
        dets(end).az = az_point + ratio * radar.beamwidth / radar.km;
        dets(end).t = t0 + M*radar.PRI/2;
    end
end

function [sum_data, del_data] = dwellData(az_point, t0, targets, radar, M)
    % raw sum and difference channel samples for one dwell (pulses x fast time)
    t_fast = (0:radar.num_samples-1) / radar.fs;
    sum_data = radar.thermal * (randn(M, radar.num_samples) + 1j*randn(M, radar.num_samples)) / sqrt(2);
    del_data = radar.thermal * (randn(M, radar.num_samples) + 1j*randn(M, radar.num_samples)) / sqrt(2);
    use_slc = radar.slc && radar.jam.on;
    if use_slc
        aux = radar.thermal * (randn(M, radar.num_samples) + 1j*randn(M, radar.num_samples)) / sqrt(2);
    end

    for m = 1:M
        tm = t0 + (m-1)*radar.PRI;
        for k = 1:numel(targets)
            [R, az] = xy2polar(targetPos(targets(k), tm));
            off = az - az_point;
            g = beamGain(off, radar); % one-way power = two-way voltage
            if g <= radar.sidelobe || R > radar.R_max
                continue
            end
            amp = sqrt(radar.SNR_ref * targets(k).rcs * (radar.R_ref/R)^4) * g;
            if radar.multipath
                amp = amp * pathFactor(R, targets(k).alt, radar)^2; % out and back
            end
            echo = amp * exp(-1j*4*pi*R/radar.lambda) * makeWaveform(t_fast - 2*R/radar.c, radar);
            sum_data(m,:) = sum_data(m,:) + echo;
            del_data(m,:) = del_data(m,:) + echo * radar.km * off / radar.beamwidth;
            if use_slc
                aux(m,:) = aux(m,:) + echo * sqrt(radar.slc_gain / g); % transmit main, receive aux
            end
        end
    end

    if radar.sea.on
        [cs, cd] = seaClutter(az_point, t0 + M*radar.PRI/2, radar, M);
        sum_data = sum_data + cs;
        del_data = del_data + cd;
    end

    % spot noise jamming, one-way so it falls off with R^2 and comes in the sidelobes too
    if radar.jam.on
        if strcmp(radar.jam.type, 'SSJ')
            [Rj, azj] = xy2polar(targetPos(targets(radar.jam.target), t0));
        else
            [Rj, azj] = xy2polar(radar.jam.pos);
        end
        off = azj - az_point;
        jnr = radar.jam.JNR * (radar.R_ref/Rj)^2 * beamGain(off, radar);
        if radar.agile_n > 1
            % frequency agility: radar hops to a random channel each dwell, the spot stays put
            f0 = (randi(radar.agile_n) - (radar.agile_n+1)/2) * radar.agile_step;
            radar.jam.mask = abs(radar.f_rx - (radar.jam.fj - f0)) <= radar.jam.Bj/2;
        end
        noise_j = bandNoise(M, radar);
        sum_data = sum_data + sqrt(jnr) * noise_j;
        if abs(off) < radar.beamwidth
            del_data = del_data + sqrt(jnr) * noise_j * radar.km * off / radar.beamwidth;
        else
            % difference sidelobes: same level as the sum sidelobes, fixed phase for this direction
            del_data = del_data + sqrt(jnr) * noise_j * exp(2j*pi*mod(7.31*off, 1));
        end
    end

    % receiver is off while transmitting
    sum_data(:, t_fast < radar.tau) = 0;
    del_data(:, t_fast < radar.tau) = 0;

    % sidelobe canceller: an auxiliary omni antenna (gain slc_gain, above the main sidelobes,
    % far below the mainlobe) sees the jammer but almost none of the target. Per dwell the
    % weight w = E[x a*] / E[|a|^2] (Wiener, estimated over all samples) removes the part of
    % each channel correlated with the auxiliary. It also adds |w|^2 x aux noise, so with the
    % jammer in the mainlobe (w large) it can make things worse: keep the output only if it
    % has less power. A mainlobe target is cancelled along with a mainlobe jammer, since its
    % aux echo times w matches its main echo. Clutter in the auxiliary is ignored.
    if use_slc
        aux = aux + sqrt(radar.jam.JNR * (radar.R_ref/Rj)^2 * radar.slc_gain) * noise_j;
        aux(:, t_fast < radar.tau) = 0;
        pa = sum(abs(aux(:)).^2);
        y = sum_data - (sum(sum_data(:) .* conj(aux(:))) / pa) * aux;
        if sum(abs(y(:)).^2) < sum(abs(sum_data(:)).^2)
            sum_data = y;
        end
        y = del_data - (sum(del_data(:) .* conj(aux(:))) / pa) * aux;
        if sum(abs(y(:)).^2) < sum(abs(del_data(:)).^2)
            del_data = y;
        end
    end
end

function g = beamGain(off, radar)
    % one-way power pattern, Gaussian mainlobe with a flat sidelobe floor
    g = max(exp(-4*log(2)*(off/radar.beamwidth)^2), radar.sidelobe);
end

function n = bandNoise(M, radar)
    % complex noise limited to the jammer band, same density as receiver noise in band
    w = (randn(M, radar.num_samples) + 1j*randn(M, radar.num_samples)) / sqrt(2);
    n = ifft(fft(w, [], 2) .* radar.jam.mask, [], 2);
end

function X = processChannel(data, radar)
    % pulse compression, optional MTI canceller, then Doppler FFT, output is range x Doppler
    M = size(data, 1);
    y = pulseCompress(data, radar);
    switch radar.mti
        case '2pulse'
            y = y(2:end,:) - y(1:end-1,:);
        case '3pulse'
            y = y(3:end,:) - 2*y(2:end-1,:) + y(1:end-2,:);
    end
    Me = size(y, 1);
    w = 0.54 - 0.46*cos(2*pi*(0:Me-1)'/(Me-1));
    X = fftshift(fft(y .* w, M, 1), 1).'; % zero pad back to M Doppler bins
end

function y = pulseCompress(data, radar)
    y = ifft(fft(data, radar.Nfft, 2) .* radar.H, [], 2);
    y = y(:, 1:radar.num_samples);
end

function v = velAxis(M, radar)
    fd = (-M/2:M/2-1) * radar.PRF / M;
    v = fd * radar.lambda / 2; % closing velocity
end

function [win, L, w] = cfarWindow(radar)
    % 2D reference window: range rows spaced by cfar_step, Doppler columns either side
    gr = radar.cfar_guard(1); gd = radar.cfar_guard(2);
    tr = radar.cfar_ref(1); td = radar.cfar_ref(2);
    step = radar.cfar_step;
    L = gr + tr*step;
    w = gd + td;
    win = zeros(2*L+1, 2*w+1);
    ref_rows = L + 1 + [-(gr + step*(tr:-1:1)), 0, gr + step*(1:tr)];
    win(ref_rows, :) = 1;
    win(L+1-gr:L+1+gr, td+1:end-td) = 0; % guard cells and CUT
end

function alpha = cfarAlpha(radar)
    % threshold multiplier for the design Pfa, exponential (square law) noise
    % CA: Pfa = (1 + a/N)^-N
    % GO/SO (n cells per half, b = a/n on the half sums X, Y):
    %   Pfa_SO = 2 sum_{k=0}^{n-1} C(n-1+k, k) (2+b)^-(n+k),  Pfa_GO = 2(1+b)^-n - Pfa_SO
    % OS (k-th smallest of N): Pfa = prod_{i=0}^{k-1} (N-i)/(N-i+a)
    % GO/SO use an effective n: windowed Doppler bins are correlated, rho_k = DFT of w^2 / sum(w^2),
    % a row of 2w+1 bins counts as (2w+1)^2 / sum_ij |rho_(i-j)|^2 independent cells
    [win, L, w] = cfarWindow(radar);
    N = sum(win(:));
    n = sum(sum(win(1:L,:)));
    M = 32;
    Me = M - strcmp(radar.mti, '2pulse') - 2*strcmp(radar.mti, '3pulse');
    wd = (0.54 - 0.46*cos(2*pi*(0:Me-1)/(Me-1))).^2;
    rho = abs(fft(wd, M)) / sum(wd);
    nc = 2*w + 1;
    [i1, i2] = meshgrid(0:nc-1);
    n = round(n * nc / sum(rho(abs(i1 - i2) + 1).^2, 'all'));
    kk = 0:n-1;
    lc = gammaln(n+kk) - gammaln(kk+1) - gammaln(n);
    so = @(b) 2*sum(exp(lc - (n+kk)*log(2+b)));
    switch radar.cfar_type
        case 'CA'
            alpha = N * (radar.Pfa^(-1/N) - 1);
            return
        case 'SOCA'
            pf = @(a) so(a/n);
        case 'GOCA'
            pf = @(a) 2*(1 + a/n)^(-n) - so(a/n);
        case 'OS'
            k = round(0.75*N);
            pf = @(a) exp(sum(log(N-(0:k-1)) - log(N-(0:k-1)+a)));
    end
    lo = log(1e-3); hi = log(1e6); % bisection in log(alpha), Pfa falls with alpha
    for it = 1:80
        mid = (lo + hi)/2;
        if pf(exp(mid)) > radar.Pfa
            lo = mid;
        else
            hi = mid;
        end
    end
    alpha = exp(hi);
end

function [ri, di, noise, cross] = cfar2D(P, radar)
    % 2D CFAR (CA, GOCA, SOCA or OS), circular in Doppler
    % GO/SO compare the leading and lagging range halves of the window
    [win, L, w] = cfarWindow(radar);
    alpha = radar.cfar_alpha;
    [Nr, M] = size(P);
    rows = radar.num_tx+L+1 : Nr-L; % no detections in the blanked region or at the far range edge
    Pp = [P(:, end-w+1:end), P, P(:, 1:w)];
    switch radar.cfar_type
        case 'CA'
            noise = conv2(Pp, win, 'same') / sum(win(:));
        case {'GOCA', 'SOCA'}
            lead = win; lead(L+1:end, :) = 0;
            lag = win; lag(1:L+1, :) = 0;
            n1 = conv2(Pp, lead, 'same') / sum(lead(:));
            n2 = conv2(Pp, lag, 'same') / sum(lag(:));
            if strcmp(radar.cfar_type, 'GOCA')
                noise = max(n1, n2);
            else
                noise = min(n1, n2);
            end
        case 'OS'
            noise = osNoise(P, win, L, w, rows, alpha);
            noise = [zeros(Nr, w), noise, zeros(Nr, w)];
    end
    noise = noise(:, w+1:end-w);
    valid = false(Nr, 1);
    valid(rows) = true;
    noise(~valid, :) = Inf;
    if radar.notch_v > 0
        noise(:, abs(velAxis(M, radar)) <= radar.notch_v) = Inf; % clutter notch
    end

    cross = P > alpha * noise;
    [ri, di] = find(cross);

    % keep only local peaks
    keep = true(size(ri));
    for k = 1:numel(ri)
        rr = ri(k)-1:ri(k)+1;
        dd = mod(di(k)-2:di(k), M) + 1;
        nb = P(rr, dd);
        keep(k) = P(ri(k), di(k)) >= max(nb(:));
    end
    ri = ri(keep);
    di = di(keep);
end

function [ri, di] = blankSidelobes(ri, di, P, radar)
    % drop detections that are just range or Doppler sidelobes of a stronger one
    M = size(P, 2);
    pk = P(sub2ind(size(P), ri, di));
    keep = true(size(ri));
    for j = 1:numel(ri)
        for i = 1:numel(ri)
            if pk(i) <= pk(j)
                continue
            end
            dd = abs(mod(di(j) - di(i) + M/2, M) - M/2);
            dr = abs(ri(j) - ri(i));
            % 6 dB margin over the expected sidelobe level for noise
            range_sl = dd <= 1 && dr <= radar.num_tx && pk(j) < 4*radar.psl*pk(i);
            dop_sl = dr <= 1 && pk(j) < 4*radar.psl_dop*pk(i);
            if range_sl || dop_sl
                keep(j) = false;
                break
            end
        end
    end
    ri = ri(keep);
    di = di(keep);
end

function dets = mergeDetections(dets, radar)
    % same target seen in neighboring beams, keep the strongest
    keep = true(1, numel(dets));
    for i = 1:numel(dets)
        for j = i+1:numel(dets)
            same = abs(dets(i).R - dets(j).R) < 2*radar.dR && ...
                abs(dets(i).vel - dets(j).vel) < 10 && ...
                abs(dets(i).az - dets(j).az) < 1.5*radar.beamwidth;
            if same
                if dets(i).snr >= dets(j).snr
                    keep(j) = false;
                else
                    keep(i) = false;
                end
            end
        end
    end
    dets = dets(keep);
end

function [tracks, next_id] = searchUpdate(tracks, dets, seg_az, next_id, radar, tp)
    % search detections update tentative tracks or start new ones,
    % anything inside a confirmed track gate is left to the track dwells
    used = false(1, numel(tracks));
    if ~isempty(dets)
        [~, order] = sort([dets.t]);
        dets = dets(order);
    end

    for d = dets
        [z, Rm] = polarMeas(d.R, d.az, tp.sigma_R, azSigma(d.snr, radar));
        skip = false;
        best = 0;
        best_d2 = tp.gate;
        for k = 1:numel(tracks)
            d2 = gateDist(kfPredict(tracks(k), d.t, tp.q), z, Rm);
            if d2 < tp.gate
                if tracks(k).confirmed
                    skip = true;
                elseif ~used(k) && d2 < best_d2
                    best = k;
                    best_d2 = d2;
                end
            end
        end
        if skip
            continue
        end

        if best > 0
            trk = kfUpdate(kfPredict(tracks(best), d.t, tp.q), z, Rm);
            trk.hits = trk.hits + 1;
            trk.misses = 0;
            if trk.hits >= tp.confirm_hits
                trk.confirmed = true;
                trk.hist(end,6) = 1;
            end
            tracks(best) = trk;
            used(best) = true;
        else
            % new tentative track, radial velocity from Doppler
            range_rate = -d.vel;
            trk.id = next_id;
            trk.x = [z(1); range_rate*sind(d.az); z(2); range_rate*cosd(d.az)];
            trk.P = zeros(4);
            trk.P([1 3],[1 3]) = Rm;
            trk.P(2,2) = 50^2;
            trk.P(4,4) = 50^2;
            trk.t = d.t;
            trk.hits = 1;
            trk.misses = 0;
            trk.confirmed = false;
            trk.hist = [d.t trk.x' 0];
            tracks(end+1) = trk;
            used(end+1) = true;
            next_id = next_id + 1;
        end
    end

    % tentative tracks that were in these beams but got no detection
    for k = 1:numel(tracks)
        if tracks(k).confirmed || used(k)
            continue
        end
        [~, az] = xy2polar(tracks(k).x(1), tracks(k).x(3));
        if any(abs(az - seg_az) <= radar.beamwidth/2)
            tracks(k).misses = tracks(k).misses + 1;
        end
    end
end

function trk = trackDwellUpdate(trk, dets, radar, tp)
    best = 0;
    best_d2 = tp.gate;
    for j = 1:numel(dets)
        [z, Rm] = polarMeas(dets(j).R, dets(j).az, tp.sigma_R, azSigma(dets(j).snr, radar));
        d2 = gateDist(kfPredict(trk, dets(j).t, tp.q), z, Rm);
        if d2 < best_d2
            best = j;
            best_d2 = d2;
        end
    end

    if best > 0
        d = dets(best);
        [z, Rm] = polarMeas(d.R, d.az, tp.sigma_R, azSigma(d.snr, radar));
        trk = kfUpdate(kfPredict(trk, d.t, tp.q), z, Rm);
        trk.hits = trk.hits + 1;
        trk.misses = 0;
    else
        trk.misses = trk.misses + 1;
    end
end

function trk = kfPredict(trk, t, q)
    dt = t - trk.t;
    F = [1 dt 0 0; 0 1 0 0; 0 0 1 dt; 0 0 0 1];
    Q1 = q^2 * [dt^3/3 dt^2/2; dt^2/2 dt];
    Q = [Q1 zeros(2); zeros(2) Q1];
    trk.x = F * trk.x;
    trk.P = F * trk.P * F' + Q;
    trk.t = t;
end

function trk = kfUpdate(trk, z, Rm)
    H = [1 0 0 0; 0 0 1 0];
    S = H * trk.P * H' + Rm;
    K = trk.P * H' / S;
    trk.x = trk.x + K * (z - H*trk.x);
    trk.P = (eye(4) - K*H) * trk.P;
    trk.hist(end+1,:) = [trk.t trk.x' trk.confirmed];
end

function d2 = gateDist(trk, z, Rm)
    H = [1 0 0 0; 0 0 1 0];
    nu = z - H*trk.x;
    S = H * trk.P * H' + Rm;
    d2 = nu' / S * nu;
end

function [z, Rm] = polarMeas(R, az, sigma_R, sigma_az)
    % range/azimuth measurement converted to x/y with its covariance
    z = [R*sind(az); R*cosd(az)];
    J = [sind(az) R*cosd(az); cosd(az) -R*sind(az)];
    Rm = J * diag([sigma_R^2, (sigma_az*pi/180)^2]) * J';
end

function s = azSigma(snr, radar)
    % monopulse angle accuracy
    s = max(radar.beamwidth / (radar.km * sqrt(2*snr)), 0.02);
end

function p = targetPos(tgt, t)
    p = tgt.pos0 + tgt.vel * t;
end

function [R, az] = xy2polar(x, y)
    if nargin == 1
        y = x(2);
        x = x(1);
    end
    R = hypot(x, y);
    az = atan2d(x, y);
end

function plotPPI(targets, tracks, det_log, t, search_az, radar, strobe_log)
    cla;
    hold on;
    % coverage
    a = linspace(search_az(1), search_az(end), 100);
    R_cov = radar.R_max / 1e3;
    plot([0 R_cov*sind(a) 0], [0 R_cov*cosd(a) 0], 'Color', [0.7 0.7 0.7]);

    % jam strobes, beams in the last scan with the noise floor well above the rest
    % (sidelobe jamming raises every beam, the strobe is where it peaks)
    h_strobe = [];
    recent = strobe_log(max(1, end-numel(search_az)+1):end, :);
    floor_dB = median(recent(:,3));
    for k = 1:size(recent, 1)
        rise = recent(k,3) - max(floor_dB, 0);
        if recent(k,3) > 3 && rise > 6
            h_strobe = plot([0 R_cov*sind(recent(k,2))], [0 R_cov*cosd(recent(k,2))], ...
                'Color', [1 0 1], 'LineWidth', 0.5 + min(rise, 40)/8);
        end
    end

    h_det = plot(det_log(:,2)/1e3, det_log(:,3)/1e3, '.', 'Color', [0.3 0.5 0.9], 'MarkerSize', 5);
    tt = linspace(0, t, 50);
    for k = 1:numel(targets)
        p = targets(k).pos0 + targets(k).vel * tt;
        h_truth = plot(p(1,:)/1e3, p(2,:)/1e3, 'k--');
        plot(p(1,end)/1e3, p(2,end)/1e3, 'k^', 'MarkerFaceColor', 'k');
        text(p(1,end)/1e3 + 0.4, p(2,end)/1e3, sprintf('T%d', k));
    end
    h_trk = [];
    h_tent = [];
    for k = 1:numel(tracks)
        h = tracks(k).hist;
        if any(h(:,6))
            h = h(h(:,6) == 1, :);
            h_trk = plot(h(:,2)/1e3, h(:,4)/1e3, 'r-', 'LineWidth', 1.5);
            plot(h(end,2)/1e3, h(end,4)/1e3, 'ro');
        else
            h_tent = plot(h(:,2)/1e3, h(:,4)/1e3, 'g.');
        end
    end
    grid on;
    axis equal;
    xlim([-R_cov*0.75 R_cov*0.75]);
    ylim([0 R_cov]);
    xlabel('x (km)');
    ylabel('y (km)');
    title(sprintf('Search and Track, t = %.1f s', t));
    handles = [h_det h_truth h_trk h_tent h_strobe];
    names = {'Search Detections', 'Truth', 'Confirmed Tracks', 'Tentative Tracks', 'Jam Strobes'};
    names = names([true true ~isempty(h_trk) ~isempty(h_tent) ~isempty(h_strobe)]);
    legend(handles, names, 'Location', 'southwest');
end

function noise = osNoise(P, win, L, w, rows, alpha)
    % ordered statistic noise level, k = 3/4 of the N reference cells. Computed exactly only where
    % the cell could pass: if s_j is a reference row's j-th smallest Doppler value, fewer than
    % nr*(j-1) + ncut values lie below min over rows of s_j, so that min is a lower bound on x_(k)
    [Nr, M] = size(P);
    N = sum(win(:));
    k = round(0.75*N);
    ref_rows = find(all(win, 2)) - (L+1);
    nr = numel(ref_rows);
    ncut = sum(win(L+1,:));
    j = min(floor((k - 1 - ncut)/nr) + 1, 2*w+1);
    noise = zeros(Nr, M);
    if j >= 1
        S = zeros(Nr, M, 2*w+1);
        for c = -w:w
            S(:,:,c+w+1) = circshift(P, -c, 2);
        end
        S = sort(S, 3);
        Sj = S(:,:,j);
        lb = Inf(numel(rows), M);
        for rr = ref_rows'
            lb = min(lb, Sj(rows+rr, :));
        end
        noise(rows,:) = lb;
    end
    cand = false(Nr, M);
    cand(rows,:) = P(rows,:) > alpha * noise(rows,:);
    [ci, cj] = find(cand);
    [dr, dd] = find(win);
    idx = (ci + dr' - (L+1)) + Nr*mod(cj + dd' - (w+1) - 1, M);
    vals = sort(reshape(P(idx), size(idx)), 2);
    noise(sub2ind([Nr M], ci, cj)) = vals(:, k);
end

function sea = seaSetup(ss, h, pol, model, wind_az, radar)
    % Douglas sea state -> wind speed and average wave height (GIT model relations):
    %   U = 3.16 SS^0.8 (m/s), h_av = 0.00452 U^2.5 (m), H1/3 ~ 1.6 h_av
    sea.on = ~isempty(ss);
    if ~sea.on
        ss = 0;
    end
    sea.ss = ss;
    sea.h = h;
    sea.pol = pol;
    sea.model = model;
    sea.wind_az = wind_az;
    sea.U = 3.16 * ss^0.8;
    sea.h_av = 0.00452 * sea.U^2.5;
    sea.h_sig = 1.6 * sea.h_av;
    sea.ae = 4/3 * 6371e3; % 4/3 earth radius
    sea.R_hor = sqrt(2*sea.ae*h);

    % Doppler: Gaussian spectrum, spread sigma_v = 0.101 U (Nathanson), mean drift toward the
    % radar looking upwind of ~0.25 U for HH and ~0.15 U for VV (HH sees more fast breaking scatterers)
    Ud = max(sea.U, 1);
    sea.sigma_v = 0.101 * Ud;
    sea.v0 = (0.15 + 0.10*strcmp(pol, 'HH')) * Ud;

    % Ward K shape polarization constant, and difference channel clutter power relative to sum
    % (Gaussian two-way pattern weighted by (km off/bw)^2: km^2/(16 ln 2))
    sea.k_pol = 1.39 + 0.70*strcmp(pol, 'HH');
    sea.del_ratio = radar.km^2 / (16*log(2));

    % texture field: K travelling cosines at the wave group scale, twice the Pierson-Moskowitz
    % peak wavelength (lambda_p = 2 pi U^2 / (0.877^2 g)) but at least 10 range cells so the texture
    % is ~constant across the matched filter mainlobe (Ward's shape is per resolution cell),
    % directions spread 25 deg about downwind
    K = 64;
    g = 9.81;
    sea.lam_tex = max(2 * 2*pi*Ud^2 / (0.877^2*g), 10*radar.c/(2*radar.B));
    sea.kx = zeros(K, 1); sea.ky = sea.kx; sea.wt = sea.kx; sea.ph = sea.kx;
    sea.folds = 1;
    if sea.on
        kk = 2*pi/sea.lam_tex * exp(0.25*randn(K, 1));
        dir = wind_az + 180 + 25*randn(K, 1);
        sea.kx = kk .* sind(dir);
        sea.ky = kk .* cosd(dir);
        sea.wt = sqrt(g*kk); % deep water dispersion
        sea.ph = 2*pi*rand(K, 1);
        % range ambiguous (second time around) clutter out to the horizon
        sea.folds = min(max(ceil(sea.R_hor / radar.R_max), 1), 8);
    end
end

function s0 = seaSigma0(sea, psi, radar, look)
    % mean sea reflectivity (linear m^2/m^2), psi = grazing angle (deg), look = az from upwind (deg)
    switch sea.model
        case 'NRL'
            % Gregers-Hansen & Mital (NRL 2012), 0.1-60 deg grazing, 0.5-35 GHz, SS 0-6:
            % s0(dB) = c1 + c2 log10(sin psi) + (27.5 + c3 psi) log10(f_GHz) / (1 + 0.95 psi)
            %          + c4 (SS+1)^(1/(2 + 0.085 psi + 0.033 SS)) + c5 psi^2
            if strcmp(sea.pol, 'HH')
                c = [-73.00 20.78 7.351 25.65 0.00540];
            else
                c = [-50.79 25.93 0.7093 21.58 0.00211];
            end
            p = min(psi, 60);
            dB = c(1) + c(2)*log10(sind(p)) + (27.5 + c(3)*p) .* log10(radar.fc/1e9) ./ (1 + 0.95*p) ...
                + c(4)*(sea.ss + 1).^(1 ./ (2 + 0.085*p + 0.033*sea.ss)) + c(5)*p.^2;
        case 'GIT'
            % Horst, Dyer & Tuley (GIT 1978), 1-100 GHz, 0.1-10 deg grazing (psi in rad, lambda in m):
            % roughness   s_phi = (14.4 lambda + 5.5) psi h_av / lambda
            % interference  A_i = s_phi^4 / (1 + s_phi^4)
            % up/downwind   A_u = exp(0.2 cos(phi) (1 - 2.8 psi) (lambda + 0.015)^-0.4)
            % wind          A_w = (1.94 U / (1 + U/15.4))^(1.1 (lambda + 0.015)^-0.4)
            % s0_HH = 3.9e-6 lambda psi^0.4 A_i A_u A_w
            % s0_VV(dB) = s0_HH(dB) - 1.05 ln(h_av + 0.015) + 1.09 ln(lambda) + 1.27 ln(psi + 1e-4) + 9.7   (< 3 GHz)
            %           = s0_HH(dB) - 1.73 ln(h_av + 0.015) + 3.76 ln(lambda) + 2.46 ln(psi + 1e-4) + 22.2  (3-10 GHz)
            lam = radar.lambda;
            p = min(psi, 10) * pi/180;
            q = (lam + 0.015)^(-0.4);
            sphi = (14.4*lam + 5.5) * p * sea.h_av / lam;
            Ai = sphi.^4 ./ (1 + sphi.^4);
            Au = exp(0.2*cosd(look)*(1 - 2.8*p)*q);
            Aw = (1.94*sea.U / (1 + sea.U/15.4))^(1.1*q);
            dB = 10*log10(3.9e-6 * lam * p.^0.4 .* Ai .* Au * Aw);
            if strcmp(sea.pol, 'VV')
                if radar.fc < 3e9
                    dB = dB - 1.05*log(sea.h_av + 0.015) + 1.09*log(lam) + 1.27*log(p + 1e-4) + 9.7;
                else
                    dB = dB - 1.73*log(sea.h_av + 0.015) + 3.76*log(lam) + 2.46*log(p + 1e-4) + 22.2;
                end
            end
    end
    s0 = 10.^(dB/10);
end

function [cnr, nu, Rf, psi] = clutterProfile(radar, az)
    % mean clutter power per scatterer (one per range sample, relative to noise per sample)
    % and K shape, for each range fold (rows)
    % grazing angle on a 4/3 earth: sin(psi) = h/R + h^2/(2 ae R) - R/(2 ae), no clutter past the horizon
    % scatterer RCS = sigma0 * R * theta_eff * dR / cos(psi), theta_eff = integral of the
    % two-way Gaussian beam = 0.753 theta_3dB (fan beam in elevation, sidelobe clutter ignored)
    sea = radar.sea;
    n = 0:radar.num_samples-1;
    th = radar.beamwidth*pi/180;
    th_eff = th * sqrt(pi/(8*log(2)));
    res = radar.c / (2*radar.B);
    look = az - sea.wind_az;
    cnr = zeros(sea.folds, radar.num_samples);
    psi = cnr;
    Rf = cnr;
    nu = ones(sea.folds, radar.num_samples);
    for f = 1:sea.folds
        R = n*radar.dR + (f-1)*radar.R_max;
        sp = sea.h./R + sea.h^2./(2*sea.ae*R) - R/(2*sea.ae);
        ok = R > sea.h & sp > 0;
        p = asind(min(sp(ok), 1));
        area = R(ok) * th_eff * radar.dR ./ cosd(min(p, 80));
        cnr(f,ok) = radar.SNR_ref * seaSigma0(sea, p, radar, look) .* area .* (radar.R_ref./R(ok)).^4;
        % Ward, Tough & Watts empirical K shape (resolution cell area Ac in m^2, 0.1-10 deg):
        % log10(nu) = 2/3 log10(psi_deg) + 5/8 log10(Ac) - k_pol - cos(2 theta_swell)/3
        Ac = res * R(ok) * th;
        lnu = 2/3*log10(min(max(p, 0.1), 10)) + 5/8*log10(Ac) - sea.k_pol - cosd(2*look)/3;
        nu(f,ok) = min(max(10.^lnu, 0.1), 100);
        Rf(f,:) = R;
        psi(f,ok) = p;
    end
end

function [cs, cd, a1, pm] = seaClutter(az, t, radar, M)
    % compound Gaussian (K distributed) sea clutter for one dwell, one scatterer per range sample:
    % power = mean (sigma0 * area) x gamma texture (fixed over the dwell), times complex Gaussian
    % speckle with a Gaussian Doppler spectrum (sets the pulse to pulse decorrelation)
    sea = radar.sea;
    [cnr, nu, Rf] = clutterProfile(radar, az);
    on = cnr > 0;

    % texture: Gaussian wave field mapped to gamma(nu, 1/nu) through the CDFs
    % (memoryless nonlinear transform), correlated over ~ a wavelength in range, slow in time
    x = Rf(on) * sind(az);
    y = Rf(on) * cosd(az);
    gs = zeros(size(x));
    for i = 1:numel(sea.kx)
        gs = gs + cos(sea.kx(i)*x + sea.ky(i)*y - sea.wt(i)*t + sea.ph(i));
    end
    gs = gs * sqrt(2/numel(sea.kx));
    u = min(max(0.5*erfc(-gs/sqrt(2)), 1e-12), 1 - 1e-12);
    tex = zeros(size(cnr));
    tex(on) = gammaincinv(u, nu(on)) ./ nu(on);
    p = sum(cnr .* tex, 1); % independent range folds add in power

    % speckle: r(m) = exp(-2 (2 pi sigma_v m T / lambda)^2) exp(j 4 pi v_mean m T / lambda)
    vm = sea.v0 * cosd(az - sea.wind_az);
    m = (0:M-1)' * radar.PRI;
    r = exp(-2*(2*pi*sea.sigma_v/radar.lambda*m).^2) .* exp(1j*4*pi*vm/radar.lambda*m);
    [V, D] = eig(toeplitz(r, r'));
    Ls = V * diag(sqrt(max(real(diag(D)), 0)));
    N = radar.num_samples;
    w1 = (randn(M, N) + 1j*randn(M, N)) / sqrt(2);
    w2 = (randn(M, N) + 1j*randn(M, N)) / sqrt(2);
    a = [(Ls*w1) .* sqrt(p); (Ls*w2) .* sqrt(sea.del_ratio*p)];

    % each scatterer returns a copy of the transmit pulse
    c = ifft(fft(a, radar.Nfft, 2) .* radar.TX, [], 2);
    cs = c(1:M, 1:N);
    cd = c(M+1:end, 1:N);
    a1 = a(1,:); % first pulse scatterer amplitudes and their mean power, for diagnostics
    pm = sum(cnr, 1);
end

function c = clutterCNR(radar, az)
    % mean clutter-to-noise per range bin after pulse compression (single pulse)
    cnr = sum(clutterProfile(radar, az), 1);
    c = conv(cnr, radar.acf2) / radar.ref_energy;
    c = c(radar.num_tx : radar.num_tx + radar.num_samples - 1);
end

function tab = clutterProfileTable(radar, Rq)
    % [range, grazing (deg), sigma0 (dB), K shape, CNR after compression (dB)], beam at 0 deg
    [~, nu, ~, psi] = clutterProfile(radar, 0);
    c = clutterCNR(radar, 0);
    i = min(round(Rq/radar.dR) + 1, radar.num_samples);
    s0 = seaSigma0(radar.sea, psi(1,i), radar, -radar.sea.wind_az);
    tab = [Rq(:), psi(1,i)', 10*log10(s0(:)), nu(1,i)', 10*log10(c(i))'];
end

function F = pathFactor(R, ht, radar)
    % one-way flat earth two-ray factor F = 1 + rho Gamma exp(-j k delta), delta = 2 h_r h_t / R,
    % applied twice (four rays), elevation beam assumed to cover both the target and its image
    % Gamma: Fresnel reflection of sea water, eps = 70 - j 60 lambda sigma, sigma = 4 S/m
    % rho: Ament rough surface factor exp(-2 (2 pi sigma_h sin(psi) / lambda)^2), sigma_h = H1/3 / 4
    sea = radar.sea;
    psi = atan((sea.h + ht) / R);
    d = 2*sea.h*ht / R;
    er = 70 - 1j*60*radar.lambda*4;
    s = sqrt(er - cos(psi)^2);
    if strcmp(sea.pol, 'HH')
        G = (sin(psi) - s) / (sin(psi) + s);
    else
        G = (er*sin(psi) - s) / (er*sin(psi) + s);
    end
    rho = exp(-2*(2*pi*(sea.h_sig/4)*sin(psi)/radar.lambda)^2);
    F = 1 + rho*G*exp(-1j*2*pi*d/radar.lambda);
end

function p = kPdf(z, nu)
    % K amplitude pdf with unit mean power: 4 nu^((nu+1)/2) z^nu K_{nu-1}(2 sqrt(nu) z) / Gamma(nu)
    x = 2*sqrt(nu)*z;
    p = exp(log(4) + (nu+1)/2*log(nu) + nu*log(z) - gammaln(nu) + log(besselk(nu-1, x, 1)) - x);
    p(z == 0) = 0;
end

function [hit, opp, nfd] = scoreDwell(dets, targets, az_point, t, radar)
    % search dwell vs truth: targets inside the 3 dB beam (Pd opportunities), whether they
    % were detected, and detections that match no target
    n = numel(targets);
    hit = zeros(1, n);
    opp = zeros(1, n);
    used = false(1, numel(dets));
    for k = 1:n
        p = targetPos(targets(k), t);
        [R, az] = xy2polar(p);
        vc = -dot(p, targets(k).vel) / R;
        match = abs([dets.R] - R) < 75 & abs([dets.vel] - vc) < 10;
        used = used | match;
        if abs(az - az_point) <= radar.beamwidth/2 && R > (radar.num_tx + 30)*radar.dR && R < radar.R_max - 1e3
            opp(k) = 1;
            hit(k) = any(match);
        end
    end
    nfd = sum(~used);
end

function pfa = pfaTest(radar, n, types, search_az, M)
    % no-target dwells across the search beams, the same data through each CFAR type;
    % counts threshold crossings per tested cell, overall and on the clutter ridge
    % (range bins with CNR > 0 dB, Doppler within 2 bins of the clutter mean)
    radar.jam.on = false;
    no_targets = struct('pos0', {}, 'vel', {}, 'rcs', {}, 'alt', {});
    vel = velAxis(M, radar);
    dv = vel(2) - vel(1);
    rs = cell(1, numel(types));
    for j = 1:numel(types)
        rs{j} = radar;
        rs{j}.cfar_type = types{j};
        rs{j}.cfar_alpha = cfarAlpha(rs{j});
    end
    cnt = zeros(numel(types), 4); % crossings, cells, clutter crossings, clutter cells
    for i = 1:n
        az = search_az(mod(i-1, numel(search_az)) + 1);
        sd = dwellData(az, (i-1)*M*radar.PRI, no_targets, radar, M);
        P = abs(processChannel(sd, radar)).^2;
        clut = false(size(P));
        if radar.sea.on
            vm = radar.sea.v0 * cosd(az - radar.sea.wind_az);
            clut(clutterCNR(radar, az) > 1, abs(vel - vm) <= 2*dv) = true;
        end
        for j = 1:numel(types)
            [~, ~, noise, cross] = cfar2D(P, rs{j});
            tested = isfinite(noise);
            cnt(j,:) = cnt(j,:) + [sum(cross(:)), sum(tested(:)), sum(cross(:) & clut(:)), sum(tested(:) & clut(:))];
        end
    end
    pfa.types = types;
    pfa.counts = cnt;
    pfa.overall = cnt(:,1) ./ cnt(:,2);
    pfa.clutter = cnt(:,3) ./ max(cnt(:,4), 1);
    pfa.alpha_dB = cellfun(@(r) 10*log10(r.cfar_alpha), rs);
end

function jt = azPredict(jt, t)
    % angle-only track, constant bearing rate, q = 0.1 deg/s^2
    dt = t - jt.t;
    F = [1 dt; 0 1];
    jt.x = F * jt.x;
    jt.P = F * jt.P * F' + 0.1^2 * [dt^3/3 dt^2/2; dt^2/2 dt];
    jt.t = t;
end

function jt = azUpdate(jt, z)
    % monopulse bearing on the jamming, sigma 0.2 deg
    H = [1 0];
    K = jt.P * H' / (H * jt.P * H' + 0.2^2);
    jt.x = jt.x + K * (z - jt.x(1));
    jt.P = (eye(2) - K*H) * jt.P;
end

function az = jammerAz(radar, targets, t)
    if strcmp(radar.jam.type, 'SSJ')
        [~, az] = xy2polar(targetPos(targets(radar.jam.target), t));
    else
        [~, az] = xy2polar(radar.jam.pos);
    end
end
