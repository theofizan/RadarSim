classdef AngleTracker < handle
%ANGLETRACKER Home-on-jam: angle-only track on a jammer's strobe.
%   hoj = tracker.AngleTracker(p)
%   hoj.searchUpdate(seg, scan)   seg: this segment's search strobes, scan: the last full scan,
%                                 both as rows [t beam_az noise_rise_dB strobe_az]
%   if hoj.active, az = hoj.predictAz(t) ... dwell ... hoj.dwellUpdate(t, rise_dB, strobe_az, bw)
%
%   A jammed beam (noise floor rise above hoj_thr_dB and hoj_contrast_dB above the scan's
%   median) gives a monopulse bearing on the jamming. An angle-only Kalman track
%   [az; az rate] starts on the first one, is updated by later strobes, and gets its own
%   dwell each frame at the predicted bearing. It is dropped after hoj_max_miss misses.
%
%   Ref: [Schleher99], [BarShalom01] (docs/references.md)

    properties (SetAccess = private)
        x = []      % [az; az rate] (deg, deg/s), [] when there is no track
        P = []
        t = 0
        misses = 0
    end
    properties (Access = private)
        cfg         % p.eccm
    end

    methods
        function obj = AngleTracker(p)
            obj.cfg = p.eccm;
        end

        function tf = active(obj)
            tf = ~isempty(obj.x);
        end

        function searchUpdate(obj, seg, scan)
            c = obj.cfg;
            [pk, ip] = max(seg(:,3));
            if isempty(pk) || ~(pk > c.hoj_thr_dB && pk - max(median(scan(:,3)), 0) > c.hoj_contrast_dB)
                return
            end
            z = seg(ip,4);
            if ~obj.active()
                obj.x = [z; 0];
                obj.P = diag([1, 1]);
                obj.t = seg(ip,1);
                obj.misses = 0;
            else
                obj.predictTo(seg(ip,1));
                obj.correct(z);
            end
        end

        function az = predictAz(obj, t)
            obj.predictTo(t);
            az = obj.x(1);
        end

        function dwellUpdate(obj, t, rise_dB, strobe_az, beamwidth)
            obj.predictTo(t);
            if rise_dB > obj.cfg.hoj_thr_dB && abs(strobe_az - obj.x(1)) < beamwidth/2
                obj.correct(strobe_az);
                obj.misses = 0;
            else
                obj.misses = obj.misses + 1;
                if obj.misses >= obj.cfg.hoj_max_miss
                    obj.x = [];
                    obj.P = [];
                end
            end
        end
    end

    methods (Access = private)
        function predictTo(obj, t)
            dt = t - obj.t;
            F = [1 dt; 0 1];
            obj.x = F * obj.x;
            obj.P = F * obj.P * F' + obj.cfg.hoj_q^2 * [dt^3/3 dt^2/2; dt^2/2 dt];
            obj.t = t;
        end

        function correct(obj, z)
            H = [1 0];
            K = obj.P * H' / (H * obj.P * H' + obj.cfg.hoj_sigma^2);
            obj.x = obj.x + K * (z - obj.x(1));
            obj.P = (eye(2) - K*H) * obj.P;
        end
    end
end
