function p = defaults()
%DEFAULTS Every tunable parameter of the radar and the simulation, with its default.
%   p = config.defaults() returns a nested struct. Scenarios override parts of it
%   (see +scenarios/template.m), and runScenario takes 'section.field', value pairs
%   on top of that, e.g. runScenario('baseline', 'proc.cfar.type', 'OS').
%
%   Sections
%     radar     hardware: RF, antenna, receiver, link budget, platform
%     waveform  waveform modes (pulse + PRF + pulses per dwell) and which dwell uses which
%     proc      signal processor: MTI, Doppler, CFAR, sidelobe blanking, beam merge
%     sched     scheduler: search raster, frame layout, track revisit limits
%     track     track manager: Kalman filter, gating, confirmation and deletion
%     eccm      electronic counter-countermeasures
%     env       environment: sea surface and propagation
%     sim       run control: duration, seed, plotting, diagnostics
%
%   Coordinates: radar at the origin, x east, y north (boresight), azimuth in degrees
%   measured from +y toward +x. Velocities in m/s, closing velocity positive inbound.

%% Radar hardware
p.radar.fc = 3e9;                 % carrier frequency (Hz)
p.radar.fs = 12.5e6;              % complex ADC sample rate (Hz), also the receiver noise bandwidth
p.radar.Pt = 400;                 % peak transmit power (W)
p.radar.G_dB = 34;                % antenna gain, mainlobe peak (dB)
p.radar.NF_dB = 3;                % receiver noise figure (dB)
p.radar.loss_dB = 4;              % two-way system losses (dB)
p.radar.snr_override_dB = [];     % [] = use the link budget above; a number forces the single
                                  % pulse SNR per sample for 1 m^2 at 20 km (dB)
p.radar.height = 20;              % antenna height above the sea (m), ~20 ship mast, ~3000 aircraft
p.radar.pol = 'HH';               % polarization, 'HH' or 'VV'

% antenna: Gaussian mainlobe with a flat sidelobe floor, amplitude comparison monopulse in azimuth
p.radar.antenna.type = 'gaussian'; % 'gaussian', 'aperture', 'array' or 'table' (antenna.model)
p.radar.antenna.aperture_m = [];  % 'aperture': length (m), [] = sized for radar.beamwidth
p.radar.antenna.elements = 16;    % 'array': number of elements
p.radar.antenna.spacing = 0.5;    % 'array': element spacing (wavelengths)
p.radar.antenna.taper = 'hamming'; % 'aperture'/'array': 'uniform', 'hamming' or 'hann'
p.radar.antenna.element_exp = 1;  % 'array': element pattern cos^n
p.radar.antenna.scan = 'electronic'; % 'array': 'electronic' (phase steering) or 'mechanical'
p.radar.antenna.table_file = '';  % 'table': CSV of az (deg), sum gain (dB), [difference gain (dB)]
p.radar.beamwidth = 3;            % 3 dB azimuth beamwidth (deg): 'gaussian' (and 'aperture' sizing)
p.radar.sidelobe_dB = -30;        % one-way sidelobe level (dB below peak)
p.radar.km = 1.6;                 % monopulse slope (difference/sum per beamwidth)
p.radar.aux_channel = false;      % auxiliary omni channel for a sidelobe canceler
p.radar.aux_gain_dB = -20;        % auxiliary gain relative to the mainlobe peak (one-way)

% transmit / receive isolation
p.radar.blanking = true;          % receiver off while transmitting (switched antenna); false for
                                  % full duplex (separate transmit and receive antennas)
p.radar.leakage_dB = -Inf;        % direct transmit-to-receive leakage relative to Pt (dB), e.g.
                                  % -50 for nearby patch antennas; -Inf = none
p.radar.leakage_jitter_deg = 0.5; % pulse-to-pulse phase jitter of the leakage (deg rms)
p.radar.leakage_del_dB = -10;     % leakage into the difference channel relative to the sum

% receiver impairments, all off by default (scene.receiverImpairments); the processor does
% not correct them, so they show what an imperfect front end costs
p.radar.adc_bits = [];            % ADC resolution per I and Q (bits), [] = ideal
p.radar.adc_headroom_dB = 30;     % ADC full scale over the noise rms of one I/Q component (dB)
p.radar.iq_gain_imbalance_dB = 0; % Q branch gain relative to I (dB)
p.radar.iq_phase_imbalance_deg = 0; % quadrature phase error (deg)
p.radar.dc_offset_dB = -Inf;      % DC offset power relative to the noise per sample (dB)
p.radar.mono_gain_error_dB = 0;   % difference channel gain error relative to sum (dB)
p.radar.mono_phase_error_deg = 0; % difference channel phase error relative to sum (deg)

%% Waveform modes
% A mode is everything that defines one dwell's transmission: pulse type, length, bandwidth,
% PRF and number of pulses. Add modes with waveform.mode(...), then point a dwell type at one
% with p.waveform.assign. Pulse types:
%   'LFM'          linear FM chirp (Hamming taper on receive by default)
%   'phase'        polyphase/binary code, phase_code 'P4' or 'Barker13'
%   'LFM+phase'    num_chips LFM sub-chirps with P4 stepped phase between them
%   'stepped LFM'  sweeps 0 -> step*f for each entry of step_mult, f = B / max(step_mult)
p.waveform.modes.search = waveform.mode('type', 'LFM+phase', 'tau', 20e-6, 'B', 5e6, ...
    'PRF', 5e3, 'pulses', 32, 'num_chips', 16);
p.waveform.modes.track = waveform.mode('type', 'LFM+phase', 'tau', 20e-6, 'B', 5e6, ...
    'PRF', 5e3, 'pulses', 32, 'num_chips', 16);
p.waveform.assign.search = 'search';   % mode used by search dwells
p.waveform.assign.track = 'track';     % mode used by track revisit dwells
p.waveform.assign.hoj = 'track';       % mode used by home-on-jam dwells

%% Signal processor
p.proc.mti = 'none';              % 'none', '2pulse' or '3pulse' canceler, or 'mean' (zero-Doppler
                                  % canceler: removes leakage and stationary clutter) before the FFT
p.proc.notch_v = 0;               % no detections within +/- this closing velocity (m/s), 0 = off
p.proc.cfar.type = 'CA';          % 'CA', 'GOCA', 'SOCA' or 'OS'
p.proc.cfar.pfa = 1e-6;           % design false alarm probability per cell
p.proc.cfar.guard = [2 1];        % guard cells [range doppler] each side of the cell under test
p.proc.cfar.ref = [8 2];          % reference cells [range doppler] each side
p.proc.cfar.os_rank = 0.75;       % OS-CFAR: k-th smallest = os_rank x reference cells
p.proc.doppler_sidelobe_dB = -40; % Doppler sidelobe level of the Hamming window, for the blanker
p.proc.blank_margin_dB = 6;       % margin over the expected sidelobe level before blanking
p.proc.merge.range_bins = 2;      % same target in neighboring beams: within this many range bins,
p.proc.merge.vel = 10;            %   this closing velocity (m/s)
p.proc.merge.beamwidths = 1.5;    %   and this many beamwidths in azimuth
p.proc.use_mex = false;           % run the compiled processDwell_mex (tools/build_mex.m) instead
                                  % of the MATLAB code: identical results; on a desktop MATLAB's
                                  % own FFT/sort libraries are faster, so this is for verifying
                                  % the generated C that an embedded target would run

%% Scheduler
p.sched.search_sector = [-45 45]; % search azimuth limits (deg)
p.sched.beam_spacing = [];        % search beam spacing (deg), [] = one beamwidth
p.sched.beams_per_segment = 8;    % search beams between each round of track dwells
p.sched.dwell_slot = 0;           % fixed dwell clock (s): every dwell occupies max(CPI, dwell_slot),
                                  % the rest being antenna step / settle and retune time; 0 = back
                                  % to back CPIs, 0.1 = the 10 Hz dwell clock of a real-time port
p.sched.max_track_az = 60;        % no track dwells beyond this azimuth (deg)
p.sched.max_track_dwells = Inf;   % track dwells per frame; with more confirmed tracks than this,
                                  % the ones updated longest ago go first
p.sched.revisit = 'frame';        % 'frame': every confirmed track every frame; 'adaptive': only
                                  % when its predicted angle uncertainty or age calls for it;
                                  % 'none': track while scan (search detections update tracks)
p.sched.revisit_sigma = 0.3;      % adaptive: revisit when predicted angle sigma > this x beamwidth
p.sched.max_revisit_interval = 1; % adaptive: revisit at least this often (s)

%% Track manager
p.track.filter = 'cv';            % 'cv' constant velocity Kalman filter, or 'imm': two constant
                                  % velocity models (q and imm_q_high) mixed by likelihood
p.track.q = 3;                    % white acceleration noise of the constant velocity model (m/s^2)
p.track.imm_q_high = 40;          % IMM maneuver model acceleration noise (m/s^2)
p.track.imm_switch = [0.01 0.1];  % IMM P(quiet -> maneuver), P(maneuver -> quiet) per update
p.track.sigma_R = 10;             % range measurement accuracy (m)
p.track.min_sigma_az = 0.02;      % floor on the monopulse angle accuracy (deg)
p.track.gate = 13.8;              % chi-square gate, 2 dof (13.8 = 99.9%)
p.track.confirm_hits = 3;         % hits to confirm a tentative track
p.track.max_miss_tentative = 2;   % misses that delete a tentative track
p.track.max_miss_confirmed = 3;   % consecutive misses that delete a confirmed track
p.track.keep_deleted = Inf;       % deleted tracks kept for scoring/display (cap it for long live runs)
p.track.doppler_init = true;      % start tracks with the Doppler radial velocity (turn off when
                                  % targets can exceed the unambiguous velocity)
p.track.init_vel_sigma = 50;      % initial velocity uncertainty per axis (m/s)

%% ECCM
p.eccm.agile_channels = 1;        % > 1: hop the carrier each dwell over this many channels
p.eccm.agile_step = 10e6;         % agile channel spacing (Hz)
p.eccm.slc = false;               % sidelobe canceler (turns on radar.aux_channel)
p.eccm.hoj = false;               % home-on-jam: angle-only track on the jam strobe
p.eccm.hoj_thr_dB = 10;           % noise floor rise that counts as a jammed beam
p.eccm.hoj_contrast_dB = 6;       % strobe must also be this far above the scan median
p.eccm.hoj_sigma = 0.2;           % jam strobe bearing accuracy (deg)
p.eccm.hoj_q = 0.1;               % angle track acceleration noise (deg/s^2)
p.eccm.hoj_max_miss = 5;          % misses that drop the angle track

%% Environment
p.env.sea_state = [];             % Douglas sea state 0-6, [] = no sea clutter
p.env.sigma0_model = 'NRL';       % 'NRL' (0.1-60 deg grazing) or 'GIT' (0.1-10 deg grazing)
p.env.wind_az = 0;                % azimuth the wind and swell come from (deg)
p.env.multipath = false;          % four-ray sea surface lobing on targets (uses target altitude)
p.env.ground.on = false;          % land clutter (scene.ground): constant gamma + discretes
p.env.ground.gamma_dB = -15;      % constant-gamma reflectivity (dB): -10 urban .. -25 flat open
p.env.ground.spread_mps = 0.2;    % rms intrinsic clutter motion (m/s), windblown foliage
p.env.ground.max_range = 2e3;     % ground clutter visible out to (m)
p.env.ground.discretes = 25;      % strong stationary scatterers (buildings, poles)
p.env.ground.discrete_rcs_dB = [5 30]; % their RCS range (dBsm)

%% Run control
p.sim.duration = 15;              % simulated time (s)
p.sim.seed = 1;                   % random seed ([] leaves the generator alone)
p.sim.range_walk_tol = 0.01;      % a target whose range changes less than this fraction of a
                                  % range bin over a dwell is synthesized as one pulse (faster)
p.sim.score = struct('match_R', 75, 'match_v', 10, 'coverage_R', 300, 'false_track_R', 500);
                                  % scoring tolerances (m, m/s): detection-to-truth match,
                                  % coverage radius, false-track RMS error
p.sim.live_plot = true;           % live PPI display while running (MATLAB desktop only)
p.sim.live_interval = 0.1;        % simulated seconds between display/video frames (10 Hz)
p.sim.display = 'ppi';            % live display: 'ppi' (PPI, range-Doppler, beam timeline) or
                                  % 'console' (adds an A-scope and a live track table)
p.sim.video = '';                 % file name to record the run as a video, e.g. 'run.mp4'
p.sim.video_fps = 10;             % video playback rate; 10 with a 0.1 s interval = real time
p.sim.video_size = [1280 720];    % video frame size (pixels)
p.sim.make_plots = true;          % result figures at the end
p.sim.verbose = true;             % print the setup and results
p.sim.clutter_diag = false;       % clutter-only dwells: CNR and amplitude statistics vs the model
p.sim.diag_az = -35;              % beam for the diagnostic range-Doppler map (deg)
p.sim.pfa_test_dwells = 0;        % > 0: no-target dwells to measure each CFAR type's Pfa
p.sim.pfa_test_cfar = {'CA', 'GOCA', 'SOCA', 'OS'}; % CFAR types the Pfa test compares
end
