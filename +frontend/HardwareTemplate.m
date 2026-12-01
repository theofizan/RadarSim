classdef HardwareTemplate < handle
%HARDWARETEMPLATE Skeleton of a hardware front end. Copy, rename, fill in the TODOs.
%   The radar (RadarController) only ever calls the two methods below. Implement them for
%   your exciter / antenna / receiver and the scheduler, signal processor and tracker run
%   unchanged. See docs/hardware.md for the mapping of every simulator quantity to hardware.
%
%   fe = frontend.HardwareTemplate(p, hw);   % p, hw: config.build + config.derive
%   ctrl = RadarController(p, hw);
%   ctrl.calibrate(fe);
%   t = 0; while true, [frame, t] = ctrl.runFrame(fe, t); end
%
%   Contract for the returned cube (identical to scene.Scene)
%     sum, del  M x N complex double, M = wf.M pulses, N = wf.num_samples samples per PRI,
%               sample 1 at the start of transmission, at sample rate hw.fs
%     scaling   receiver noise of unit power per sample (divide the raw ADC samples by the
%               measured noise rms, see calibrateNoise)
%     blanking  samples while transmitting (t < wf.tau) set to zero
%     del       azimuth difference channel, phase matched to sum so that real(del/sum) =
%               km x (target offset / beamwidth) for a target off boresight
%     aux       auxiliary omni channel if p.radar.aux_channel, else []
%     dwell     the request, returned unchanged

    properties (SetAccess = private)
        hw              % hardware constants (config.derive)
        noise_rms = 1   % ADC counts rms per channel with the input terminated
    end

    methods
        function obj = HardwareTemplate(p, hw) %#ok<INUSD> p: radar parameters, for your hardware setup
            obj.hw = hw;
            % TODO: open the SDR / digitizer / exciter connections
            %   - complex sample rate hw.fs on transmit and receive
            %   - center frequency hw.fc (dwell.freq_offset is added per dwell for agility)
            %   - shared clock and trigger between transmit and receive, so receive sample 1
            %     lines up with the start of each transmitted pulse (measure and remove any
            %     fixed delay: a corner reflector at a known range is the usual check)
            %   - receive channels: sum, azimuth difference (and auxiliary if used)
            error('frontend:notImplemented', ['HardwareTemplate is a skeleton. Copy it and ' ...
                'implement the hardware calls (see docs/hardware.md).']);
        end

        function cube = transmitReceive(obj, dwell, wf)
            % 1. Point the beam: dwell.az (deg from boresight; mechanical, phased array or
            %    a fixed beam if the antenna does not steer).
            % 2. Tune: hw.fc + dwell.freq_offset.
            % 3. Load the pulse train: wf.tx (num_tx samples, unit amplitude) followed by
            %    zeros to fill one PRI of wf.num_samples, repeated wf.M times at wf.PRF
            %    (waveform.export writes exactly this). Scale to the DAC's full scale.
            % 4. Trigger, and capture wf.M x wf.num_samples complex samples per channel.
            % 5. Scale to unit noise, blank the transmit samples, return the cube.
            raw_sum = zeros(wf.M, wf.num_samples); % TODO: captured sum channel
            raw_del = zeros(wf.M, wf.num_samples); % TODO: captured difference channel
            cube = obj.pack(raw_sum, raw_del, [], dwell, wf);
        end

        function cube = noiseOnly(obj, dwell, wf)
            % Transmitter off (or a dummy load on the receiver input): one dwell of noise.
            % Used by the signal processor to set its noise floor reference for each mode.
            raw_sum = zeros(wf.M, wf.num_samples); % TODO: capture with the transmitter off
            raw_del = zeros(wf.M, wf.num_samples);
            cube = obj.pack(raw_sum, raw_del, [], dwell, wf);
        end

        function calibrateNoise(obj, raw)
            % Set the ADC noise rms from a noise-only capture, so cubes come out with unit
            % noise power per sample as the CFAR and SNR estimates assume.
            obj.noise_rms = sqrt(mean(abs(raw(:)).^2));
        end
    end

    methods (Access = private)
        function cube = pack(obj, raw_sum, raw_del, raw_aux, dwell, wf)
            blank = (0:wf.num_samples-1) / obj.hw.fs < wf.tau;
            S = raw_sum / obj.noise_rms;
            D = raw_del / obj.noise_rms;
            S(:, blank) = 0;
            D(:, blank) = 0;
            A = [];
            if ~isempty(raw_aux)
                A = raw_aux / obj.noise_rms;
                A(:, blank) = 0;
            end
            cube = struct('sum', S, 'del', D, 'aux', A, 'dwell', dwell);
        end
    end
end
