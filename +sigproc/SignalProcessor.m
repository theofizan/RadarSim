classdef SignalProcessor < handle
%SIGNALPROCESSOR IQ dwell -> detections. Knows only the IQ cube, the waveform it used and
%   the antenna constants, never the truth, so the same chain runs on recorded or live data.
%
%   proc = sigproc.SignalProcessor(p, hw)
%   proc.calibrate(cube, wf)       noise-only dwell -> reference noise floor for mode wf
%   out = proc.process(cube, wf)   one dwell
%
%   Chain per dwell
%     [sidelobe canceller] -> pulse compression -> [MTI] -> Doppler FFT (Hamming)
%     -> 2D CFAR (CA/GOCA/SOCA/OS) -> local peaks -> sidelobe blanking
%     -> parabolic range interpolation, monopulse azimuth, SNR estimate
%   Also measures the noise floor rise against calibration and a whole-map monopulse
%   bearing (the jammer's bearing when jamming dominates the beam): the jam strobe.
%
%   out fields
%     dets           detection struct array (sigproc.emptyDetections)
%     P              range x Doppler power map
%     noise_rise_dB  median map power over the calibrated noise floor (dB)
%     strobe_az      power-weighted monopulse bearing of the whole map (deg)
%
%   Ref: [Richards14], [Sherman11] (docs/references.md)

    properties (SetAccess = private)
        cfg     % p.proc
        hw      % antenna constants (beamwidth, km)
        slc     % sidelobe canceller on/off
        cal     % calibrated noise floor (median map power) per waveform mode
    end
    properties (Access = private)
        alphas  % CFAR threshold multipliers per waveform mode
    end

    methods
        function obj = SignalProcessor(p, hw)
            obj.cfg = p.proc;
            obj.hw = hw;
            obj.slc = p.eccm.slc;
            obj.cal = struct();
            obj.alphas = struct();
        end

        function calibrate(obj, cube, wf)
            P = abs(sigproc.rangeDoppler(cube.sum, wf, obj.cfg.mti)).^2;
            obj.cal.(wf.name) = median(P(:));
        end

        function a = alpha(obj, wf)
            % CFAR threshold multiplier for this mode, computed once
            if ~isfield(obj.alphas, wf.name)
                obj.alphas.(wf.name) = sigproc.cfarAlpha(obj.cfg.cfar, wf.cfar_step, wf.M, obj.cfg.mti);
            end
            a = obj.alphas.(wf.name);
        end

        function out = process(obj, cube, wf)
            dwell = cube.dwell;
            S = cube.sum;
            D = cube.del;
            if obj.slc && ~isempty(cube.aux)
                S = sigproc.sidelobeCanceller(S, cube.aux);
                D = sigproc.sidelobeCanceller(D, cube.aux);
            end
            Xs = sigproc.rangeDoppler(S, wf, obj.cfg.mti);
            Xd = sigproc.rangeDoppler(D, wf, obj.cfg.mti);
            P = abs(Xs).^2;

            out.noise_rise_dB = 0;
            if isfield(obj.cal, wf.name)
                out.noise_rise_dB = util.db(median(P(:)) / obj.cal.(wf.name));
            end
            % monopulse on the whole map: when jamming dominates, this is the jammer's bearing
            out.strobe_az = dwell.az + real(sum(Xd(:) .* conj(Xs(:))) / sum(P(:))) * obj.hw.beamwidth / obj.hw.km;

            notch = false(1, wf.M);
            if obj.cfg.notch_v > 0
                notch = abs(wf.vel) <= obj.cfg.notch_v;
            end
            [ri, di, noise] = sigproc.cfar2d(P, obj.cfg.cfar, obj.alpha(wf), wf.cfar_step, wf.num_tx, notch);
            [ri, di] = sigproc.blankSidelobes(ri, di, P, wf.psl, util.undb(obj.cfg.doppler_sidelobe_dB), ...
                wf.num_tx, util.undb(obj.cfg.blank_margin_dB));

            dets = sigproc.emptyDetections();
            for k = 1:numel(ri)
                r = ri(k);
                d = di(k);
                y1 = P(r-1,d); y2 = P(r,d); y3 = P(r+1,d);
                den = y1 - 2*y2 + y3;
                delta = 0;
                if den ~= 0
                    delta = max(min(0.5*(y1 - y3) / den, 0.5), -0.5); % parabolic range interpolation
                end
                ratio = real(Xd(r,d) / Xs(r,d)); % monopulse
                dets(k).R = (r - 1 + delta) * wf.dR;
                dets(k).vel = wf.vel(d);
                dets(k).snr = P(r,d) / noise(r,d);
                dets(k).az = dwell.az + ratio * obj.hw.beamwidth / obj.hw.km;
                dets(k).t = dwell.t0 + wf.duration/2;
                dets(k).rbin = r;
                dets(k).dbin = d;
                dets(k).beam_az = dwell.az;
                dets(k).dwell_id = dwell.id;
            end
            out.dets = dets;
            out.P = P;
        end
    end
end
