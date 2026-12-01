classdef SignalProcessor < handle
%SIGNALPROCESSOR IQ dwell -> detections. Knows only the IQ cube, the waveform it used and
%   the antenna constants, never the truth, so the same chain runs on recorded or live data.
%
%   proc = sigproc.SignalProcessor(p, hw)
%   proc.calibrate(cube, wf)       noise-only dwell -> reference noise floor for mode wf
%   out = proc.process(cube, wf)   one dwell
%
%   Chain per dwell
%     [sidelobe canceler] -> pulse compression -> [MTI] -> Doppler FFT (Hamming)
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
        slc     % sidelobe canceler on/off
        cal     % calibrated noise floor (median map power) per waveform mode
    end
    properties (Access = private)
        alphas  % CFAR threshold multipliers per waveform mode
        prms    % plain parameter structs for sigproc.processDwell, per waveform mode
        use_mex % call the compiled processDwell_mex (tools/build_mex.m) when available
    end

    methods
        function obj = SignalProcessor(p, hw)
            obj.cfg = p.proc;
            obj.hw = hw;
            obj.slc = p.eccm.slc;
            obj.cal = struct();
            obj.alphas = struct();
            obj.prms = struct();
            obj.use_mex = p.proc.use_mex && exist('processDwell_mex', 'file') == 3;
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

        function prm = params(obj, wf)
            % plain struct of what sigproc.processDwell needs for this mode, built once
            if ~isfield(obj.prms, wf.name)
                notch = false(1, wf.M);
                if obj.cfg.notch_v > 0
                    notch = abs(wf.vel) <= obj.cfg.notch_v;
                end
                c = obj.cfg.cfar;
                obj.prms.(wf.name) = struct('H', wf.H, 'Nfft', wf.Nfft, 'M', wf.M, 'mti', obj.cfg.mti, ...
                    'cfar', struct('type', c.type, 'guard', c.guard, 'ref', c.ref, 'os_rank', c.os_rank), ...
                    'alpha', obj.alpha(wf), 'step', wf.cfar_step, 'num_tx', wf.num_tx, 'blind', wf.num_tx * obj.hw.blanking, 'notch', notch, ...
                    'psl', wf.psl, 'psl_dop', util.undb(obj.cfg.doppler_sidelobe_dB), ...
                    'margin', util.undb(obj.cfg.blank_margin_dB));
            end
            prm = obj.prms.(wf.name);
        end

        function out = process(obj, cube, wf)
            dwell = cube.dwell;
            S = cube.sum;
            D = cube.del;
            if obj.slc && ~isempty(cube.aux)
                S = sigproc.sidelobeCanceler(S, cube.aux);
                D = sigproc.sidelobeCanceler(D, cube.aux);
            end
            if obj.use_mex
                [ri, di, delta, ratio, snr, P, med, strobe] = processDwell_mex(S, D, obj.params(wf));
            else
                [ri, di, delta, ratio, snr, P, med, strobe] = sigproc.processDwell(S, D, obj.params(wf));
            end

            out.noise_rise_dB = 0;
            if isfield(obj.cal, wf.name)
                out.noise_rise_dB = util.db(med / obj.cal.(wf.name));
            end
            % monopulse ratio -> angle with the antenna calibration at this scan angle
            cal = obj.hw.ant.cal; %#ok<*PROPLC> local copy of the antenna calibration
            bw = interp1(cal(:,1), cal(:,2), dwell.az, 'linear', 'extrap');
            km = interp1(cal(:,1), cal(:,3), dwell.az, 'linear', 'extrap');
            % monopulse on the whole map: when jamming dominates, this is the jammer's bearing
            out.strobe_az = dwell.az + strobe * bw / km;

            n = numel(ri);
            dets = sigproc.emptyDetections();
            if n > 0
                c = @(v) num2cell(v(:)');
                dets = struct('R', c((ri - 1 + delta) * wf.dR), 'vel', c(wf.vel(di)), 'snr', c(snr), ...
                    'az', c(dwell.az + ratio * bw / km), ...
                    't', dwell.t0 + wf.duration/2, 'rbin', c(ri), 'dbin', c(di), ...
                    'beam_az', dwell.az, 'dwell_id', dwell.id);
            end
            out.dets = dets;
            out.P = P;
        end
    end
end
