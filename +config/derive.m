function hw = derive(p)
%DERIVE Radar hardware quantities derived from p.radar (shared by the scene and the radar).
%   hw.snr_const is the single pulse SNR per ADC sample for 1 m^2 at 1 m, so a target of RCS
%   sigma at range R has SNR = snr_const * sigma / R^4 before pulse compression:
%       SNR = Pt G^2 lambda^2 sigma / ((4 pi)^3 R^4 k T0 F fs L)
%   with the receiver noise bandwidth taken as the sample rate fs.
%
%   Ref: [Skolnik08] ch. 1, [POMR10] ch. 2, [Blake80] (docs/references.md)
    k = util.constants();
    r = p.radar;
    hw.c = k.c;
    hw.fc = r.fc;
    hw.lambda = k.c / r.fc;
    hw.fs = r.fs;
    hw.dR = k.c / (2*r.fs);          % range per sample (m)
    hw.G = util.undb(r.G_dB);
    hw.F = util.undb(r.NF_dB);
    hw.L = util.undb(r.loss_dB);
    hw.N0 = k.k * k.T0 * hw.F;        % noise density (W/Hz)
    hw.R_ref = 20e3;                  % reference range for reporting SNR (m)
    if isempty(r.snr_override_dB)
        hw.snr_const = r.Pt * hw.G^2 * hw.lambda^2 / ((4*pi)^3 * hw.N0 * r.fs * hw.L);
    else
        hw.snr_const = util.undb(r.snr_override_dB) * hw.R_ref^4;
    end
    hw.snr_ref_dB = util.db(hw.snr_const / hw.R_ref^4); % 1 m^2 at R_ref
    hw.ant = antenna.model(r, hw.lambda);     % pattern model and its calibration
    hw.beamwidth = hw.ant.beamwidth;          % 3 dB beamwidth at boresight (deg)
    hw.km = hw.ant.km;                        % monopulse slope at boresight
    hw.sidelobe = util.undb(r.sidelobe_dB);
    hw.inject_floor = hw.sidelobe;            % echoes weaker than this (one-way) are skipped
    if ~strcmp(hw.ant.type, 'gaussian')
        hw.inject_floor = 1e-6;
    end
    hw.height = r.height;
    hw.pol = r.pol;
    hw.aux_channel = r.aux_channel;
    hw.aux_gain = util.undb(r.aux_gain_dB);
    % transmit/receive: blanking while transmitting (switched single antenna), or full duplex
    % with direct leakage of the transmit pulse into the receivers
    hw.blanking = r.blanking;
    hw.Pt = r.Pt;
    hw.leak = sqrt(r.Pt * util.undb(r.leakage_dB) / (hw.N0 * r.fs)); % amplitude over noise rms
    hw.leak_phase = 0.7;
    hw.leak_jitter = r.leakage_jitter_deg * pi/180;
    hw.leak_del = util.undb(r.leakage_del_dB/2);
    % receiver impairments (scene.receiverImpairments)
    hw.adc_bits = r.adc_bits;
    hw.adc_fs = sqrt(0.5) * 10^(r.adc_headroom_dB/20);  % full scale, per I or Q component
    hw.iq_gain = 10^(r.iq_gain_imbalance_dB/20);
    hw.iq_phase = r.iq_phase_imbalance_deg * pi/180;
    hw.dc = sqrt(util.undb(r.dc_offset_dB)) * exp(1j*pi/4);
    hw.mono_gain = 10^(r.mono_gain_error_dB/20);
    hw.mono_phase = r.mono_phase_error_deg * pi/180;
end
