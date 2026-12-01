function prm = preset(name)
%PRESET Partial parameter sets for typical radars, to merge into a scenario's params.
%   scn.params = config.preset('campus_sdr');   then adjust fields as needed
%   Presets
%     'campus_sdr'  short-range radar built from a software defined radio (two coherent
%                   receive channels, 20 MS/s, 1 W with a low-cost Wi-Fi power amplifier) in
%                   the 5.8 GHz ISM band, separate transmit and receive patch arrays (full
%                   duplex, so no blind zone but -60 dB direct leakage), mechanically scanned,
%                   track while scan.
%                   Sized for drones, people and cars out to ~1.5 km over ground clutter.
%     'surveillance' the original 3 GHz search-and-track radar (the defaults)
%
%   Design numbers for 'campus_sdr' (metrics.performance prints them in full):
%     range resolution 10 m (15 MHz LFM), velocity resolution 0.32 m/s, unambiguous range
%     12 km (1.6 km recorded) and velocity +/- 162 m/s (PRF 12.5 kHz, 1024 pulses, 82 ms
%     dwell), 8-element half-wavelength array -> ~13 deg beam, 8 beams over +/- 45 deg
%     (0.8 s scan on the 10 Hz dwell clock, track while scan); 12-bit ADC
    switch name
        case 'surveillance'
            prm = struct();
        case 'campus_sdr'
            prm.radar = struct('fc', 5.8e9, 'fs', 20e6, 'Pt', 1, 'G_dB', 20, 'NF_dB', 6, ...
                'loss_dB', 3, 'height', 10, 'pol', 'VV', 'beamwidth', 13, 'sidelobe_dB', -13, ...
                'blanking', false, 'leakage_dB', -60, 'leakage_jitter_deg', 0.2, ...
                'adc_bits', 12, 'adc_headroom_dB', 75);
            % 12-bit ADC: the leakage (65 dB over the noise per sample) plus nearby clutter peak
            % ~72 dB over the noise of one I/Q component, so full scale sits 75 dB up and the noise
            % is only ~0.36 LSB rms; quantization then costs ~2 dB of SNR (docs/cpp_port.md)
            prm.radar.antenna = struct('type', 'array', 'elements', 8, 'spacing', 0.5, ...
                'taper', 'uniform', 'element_exp', 1, 'scan', 'mechanical');
            % PRF 12.5 kHz x 1024 pulses: 28.8 dB of Doppler gain (the drones need it) and 0.32 m/s
            % bins (a 1.4 m/s walker sits 4 bins from the clutter); +/-162 m/s unambiguous; a
            % 1.6 km receive gate keeps the cube small (1024 x 213)
            m = waveform.mode('type', 'LFM', 'tau', 5e-6, 'B', 15e6, 'PRF', 12.5e3, 'pulses', 1024, ...
                'rx_window', 2*1.6e3/299792458);
            prm.waveform.modes = struct('search', m, 'track', m);
            % zero-Doppler clutter and leakage are notched; range-only greatest-of CFAR copes
            % with the edges of buildings and the clutter boundary
            % zero-Doppler canceler removes the stable leakage and stationary clutter; the notch
            % catches what wind-blown clutter leaves around zero
            prm.proc = struct('mti', 'mean', 'notch_v', 0.4);
            % 8 reference cells each side, spaced cfar_step bins: the untested zone at the start
            % of the range window is (2 + 8 x step) bins (~200 m), short enough for close walkers
            prm.proc.cfar = struct('type', 'GOCA', 'pfa', 1e-7, 'guard', [2 0], 'ref', [8 0]);
            prm.proc.merge = struct('range_bins', 2, 'vel', 2, 'beamwidths', 1.5);
            prm.sched = struct('search_sector', [-45 45], 'beams_per_segment', 8, 'dwell_slot', 0.1, ...
                'revisit', 'none', ...
                'max_track_az', 50);
            prm.track = struct('filter', 'imm', 'q', 0.5, 'imm_q_high', 6, 'sigma_R', 3, ...
                'confirm_hits', 3, 'max_miss_tentative', 2, 'max_miss_confirmed', 4, ...
                'init_vel_sigma', 15, 'gate', 16);
            prm.env = struct('sea_state', [], 'multipath', false);
            prm.sim = struct('range_walk_tol', 0.1);
            prm.sim.score = struct('match_R', 25, 'match_v', 3, 'coverage_R', 30, 'false_track_R', 50);
            prm.env.ground = struct('on', true, 'gamma_dB', -15, 'spread_mps', 0.2, ...
                'max_range', 1.5e3, 'discretes', 25, 'discrete_rcs_dB', [5 30]);
        otherwise
            error('config:preset', 'Unknown preset ''%s''. Available: campus_sdr, surveillance.', name);
    end
end
