classdef Scene < handle
%SCENE Scene generator: the world plus the radar's RF front end, up to the ADC.
%   world = scene.Scene(p, scn, hw)
%   cube  = world.transmitReceive(dwell, wf)   raw IQ for one dwell
%   cube  = world.noiseOnly(dwell, wf)         receiver noise only (noise calibration)
%   tr    = world.truth(t)                     target positions/velocities (for scoring only)
%
%   This is the one place that knows the truth. Everything on the radar side (signal
%   processor, track manager, scheduler) sees only the IQ cube this class returns, so in a
%   hardware implementation this class is what gets replaced by the exciter, antenna and
%   receiver.
%
%   The IQ cube (struct)
%     sum, del   M pulses x N range samples, complex, unit-power receiver noise per sample
%     aux        auxiliary omni channel (when hw.aux_channel), [] otherwise
%     dwell      the dwell request it answers
%
%   What it models: targets with RCS fluctuation (Swerling 0-4) and optional four-ray sea
%   multipath, Gaussian mainlobe + flat sidelobe antenna with amplitude monopulse, K
%   distributed sea clutter with range folding, spot noise jammers (self screening or stand
%   off), optional receiver impairments (ADC, I/Q imbalance, DC, monopulse mismatch; see
%   scene.receiverImpairments), receiver blanking during transmit. Targets beyond the unambiguous range fold in
%   (second-time-around echoes): the echo received in PRI m was sent by pulse m - k, k = the
%   number of whole PRIs in the round trip, so it appears at range R - k R_max and is missing
%   from the first k pulses of the dwell. Targets in the antenna sidelobes are not injected.
%
%   Ref: [Swerling60], [Sherman11], [Schleher99] (docs/references.md)

    properties (SetAccess = private)
        hw          % radar hardware (config.derive)
        targets     % struct array (scene.target)
        jammers     % struct array (scene.jammer), erp resolved
        sea         % sea surface model (scene.sea.setup)
    end

    methods
        function obj = Scene(p, scn, hw, min_res)
            % min_res: finest range resolution of the radar's waveforms, for the sea texture scale
            if nargin < 4
                min_res = hw.c / (2*hw.fs);
            end
            obj.hw = hw;
            obj.targets = scn.targets;
            obj.jammers = scn.jammers;
            for k = 1:numel(obj.jammers)
                j = obj.jammers(k);
                if ~isempty(j.jnr_dB)
                    % J/N density at R_ref in the mainlobe -> ERP
                    obj.jammers(k).erp = util.undb(j.jnr_dB) * hw.N0 * (4*pi)^2 * hw.R_ref^2 / (hw.G * hw.lambda^2);
                end
            end
            obj.sea = scene.sea.setup(p.env, hw, min_res);
        end

        function cube = transmitReceive(obj, dwell, wf, opts)
            % opts (optional struct): turn parts of the scene off for diagnostics, fields
            % targets, clutter, jammers, thermal (all true by default)
            o = struct('targets', true, 'clutter', true, 'jammers', true, 'thermal', true);
            if nargin > 3
                for f = fieldnames(opts)'
                    o.(f{1}) = opts.(f{1});
                end
            end
            hw = obj.hw; %#ok<*PROPLC> local alias of the property, for brevity
            M = wf.M;
            N = wf.num_samples;
            t_fast = (0:N-1) / hw.fs;
            t_pulse = dwell.t0 + (0:M-1) * wf.PRI;

            S = o.thermal * util.complexNoise(M, N);
            D = o.thermal * util.complexNoise(M, N);
            A = [];
            if hw.aux_channel
                A = o.thermal * util.complexNoise(M, N);
            end

            % target echoes
            for k = 1:numel(obj.targets) * o.targets
                tgt = obj.targets(k);
                rcs = obj.drawRcs(tgt, M);
                pos = scene.targetState(tgt, t_pulse);
                [R, az] = util.xy2polar(pos);
                for m = 1:M
                    if t_pulse(m) < tgt.t_on || t_pulse(m) > tgt.t_off
                        continue
                    end
                    off = az(m) - dwell.az;
                    g = scene.antennaGain(off, hw); % one-way power = two-way voltage
                    if g <= hw.sidelobe
                        continue
                    end
                    % second-time-around: whole PRIs in the round trip, sent by pulse m - k
                    tau = 2*R(m)/hw.c;
                    k_amb = floor(tau / wf.PRI);
                    if m - k_amb < 1
                        continue % its pulse went out before this dwell started
                    end
                    amp = sqrt(hw.snr_const * rcs(m) / R(m)^4) * g;
                    if obj.sea.multipath
                        amp = amp * scene.sea.pathFactor(obj.sea, hw, R(m), tgt.alt)^2; % out and back
                    end
                    echo = amp * exp(-1j*4*pi*R(m)/hw.lambda) * wf.eval(t_fast - (tau - k_amb*wf.PRI));
                    S(m,:) = S(m,:) + echo;
                    D(m,:) = D(m,:) + echo * hw.km * off / hw.beamwidth;
                    if hw.aux_channel
                        A(m,:) = A(m,:) + echo * sqrt(hw.aux_gain / g); %#ok<AGROW> transmit main, receive aux
                    end
                end
            end

            % sea clutter
            if obj.sea.on && o.clutter
                [cs, cd] = scene.sea.clutter(obj.sea, hw, wf, dwell.az, dwell.t0 + wf.duration/2);
                S = S + cs;
                D = D + cd;
            end

            % spot noise jamming: one way, so it falls off with R^2 and comes in the sidelobes too
            f_rx = (0:N-1) * hw.fs / N;
            f_rx(f_rx >= hw.fs/2) = f_rx(f_rx >= hw.fs/2) - hw.fs;
            for k = 1:numel(obj.jammers) * o.jammers
                j = obj.jammers(k);
                [pj, on] = obj.jammerPosition(k, dwell.t0);
                if ~on
                    continue
                end
                [Rj, azj] = util.xy2polar(pj);
                off = azj - dwell.az;
                jnr0 = j.erp * hw.G * hw.lambda^2 / ((4*pi)^2 * Rj^2 * hw.N0); % mainlobe peak
                % the spot sits at a fixed RF frequency, the radar may have hopped away from it
                mask = abs(f_rx - (j.fj - dwell.freq_offset)) <= j.Bj/2;
                if ~any(mask)
                    continue
                end
                nj = scene.bandNoise(M, N, mask);
                S = S + sqrt(jnr0 * scene.antennaGain(off, hw)) * nj;
                if abs(off) < hw.beamwidth
                    D = D + sqrt(jnr0 * scene.antennaGain(off, hw)) * nj * hw.km * off / hw.beamwidth;
                else
                    % difference sidelobes: same level as the sum sidelobes, fixed phase per direction
                    D = D + sqrt(jnr0 * scene.antennaGain(off, hw)) * nj * exp(2j*pi*mod(7.31*off, 1));
                end
                if hw.aux_channel
                    A = A + sqrt(jnr0 * hw.aux_gain) * nj;
                end
            end

            % receiver imperfections and the ADC, then digital blanking while transmitting
            S = scene.receiverImpairments(S, hw);
            D = scene.receiverImpairments(D, hw, true);
            blank = t_fast < wf.tau;
            S(:, blank) = 0;
            D(:, blank) = 0;
            if hw.aux_channel
                A = scene.receiverImpairments(A, hw);
                A(:, blank) = 0;
            end
            cube = struct('sum', S, 'del', D, 'aux', A, 'dwell', dwell);
        end

        function cube = noiseOnly(obj, dwell, wf)
            % receiver noise with the transmitter off and the input terminated
            S = scene.receiverImpairments(util.complexNoise(wf.M, wf.num_samples), obj.hw);
            D = scene.receiverImpairments(util.complexNoise(wf.M, wf.num_samples), obj.hw, true);
            blank = (0:wf.num_samples-1) / obj.hw.fs < wf.tau;
            S(:, blank) = 0;
            D(:, blank) = 0;
            cube = struct('sum', S, 'del', D, 'aux', [], 'dwell', dwell);
        end

        function tr = truth(obj, t)
            % positions and velocities (2 x targets) at time t, and which targets exist
            n = numel(obj.targets);
            tr.t = t;
            tr.names = {obj.targets.name};
            tr.pos = zeros(2, n);
            tr.vel = zeros(2, n);
            tr.alive = false(1, n);
            for k = 1:n
                [tr.pos(:,k), tr.vel(:,k)] = scene.targetState(obj.targets(k), t);
                tr.alive(k) = t >= obj.targets(k).t_on && t <= obj.targets(k).t_off;
            end
        end

        function [pos, on] = jammerPosition(obj, k, t)
            % jammer k position at time t; on = false while an SSJ's host does not exist
            j = obj.jammers(k);
            on = true;
            if strcmp(j.type, 'SSJ')
                h = find(strcmp({obj.targets.name}, j.host), 1);
                tgt = obj.targets(h);
                pos = scene.targetState(tgt, t);
                on = t >= tgt.t_on && t <= tgt.t_off;
            else
                pos = j.pos0 + j.vel * t;
            end
        end

        function az = jammerAz(obj, k, t)
            [~, az] = util.xy2polar(obj.jammerPosition(k, t));
        end
    end

    methods (Access = private)
        function rcs = drawRcs(~, tgt, M)
            % RCS for each pulse of the dwell
            switch tgt.swerling
                case 0
                    rcs = tgt.rcs * ones(1, M);
                case 1 % exponential power, scan to scan
                    rcs = tgt.rcs * -log(rand) * ones(1, M);
                case 2 % exponential power, pulse to pulse
                    rcs = tgt.rcs * -log(rand(1, M));
                case 3 % chi-square 4 dof, scan to scan
                    rcs = tgt.rcs * -log(rand*rand)/2 * ones(1, M);
                case 4 % chi-square 4 dof, pulse to pulse
                    rcs = tgt.rcs * -log(rand(1, M).*rand(1, M))/2;
            end
        end
    end
end
