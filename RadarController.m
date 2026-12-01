classdef RadarController < handle
%RADARCONTROLLER The radar computer: scheduler, waveform manager, signal processor and
%   track manager wired together. It talks to the outside world only through a front end
%   object with two methods,
%       cube = frontEnd.transmitReceive(dwell, wf)
%       cube = frontEnd.noiseOnly(dwell, wf)
%   which scene.Scene implements in simulation. A hardware front end with the same two
%   methods (exciter + receiver/ADC driver) would run this class unchanged.
%
%   ctrl = RadarController(p, hw)
%   ctrl.calibrate(frontEnd)            noise floor reference for every waveform mode
%   [frame, t] = ctrl.runFrame(frontEnd, t)
%
%   One frame: a search segment (beams_per_segment beams, detections merged across beams,
%   then used to start/confirm tracks), revisit dwells for confirmed tracks at their
%   predicted azimuths (every track, or only those due with sched.revisit = 'adaptive'),
%   a home-on-jam dwell if enabled and a jammer is being tracked, and finally deletion of
%   tracks with too many misses.
%
%   frame (struct)
%     t0, t1        frame start/end time (s)
%     dwells        struct array, one per dwell: dwell (request), dets, noise_rise_dB,
%                   strobe_az, P (range-Doppler power), hit (track dwells)
%     search_dets   search detections after merging across beams
%     hoj_az        jammer angle track bearing at the end of the frame (NaN if none)

    properties (SetAccess = private)
        p           % parameters
        hw          % hardware (config.derive)
        wfm         % waveform.WaveformManager
        sched       % scheduler.Scheduler
        proc        % sigproc.SignalProcessor
        tm          % tracker.TrackManager
        hoj         % tracker.AngleTracker
        strobes = zeros(0, 4)   % recent search dwells (last 10 scans): [t beam_az noise_rise_dB strobe_az]
    end

    methods
        function obj = RadarController(p, hw)
            obj.p = p;
            obj.hw = hw;
            obj.wfm = waveform.WaveformManager(p, hw);
            obj.sched = scheduler.Scheduler(p, hw, obj.wfm);
            obj.proc = sigproc.SignalProcessor(p, hw);
            obj.tm = tracker.TrackManager(p, hw);
            obj.hoj = tracker.AngleTracker(p);
        end

        function calibrate(obj, fe)
            for name = obj.wfm.modeNames()
                wf = obj.wfm.get(name{1});
                dw = obj.sched.makeCalDwell(name{1}, 0);
                obj.proc.calibrate(fe.noiseOnly(dw, wf), wf);
            end
        end

        function [rec, t] = executeDwell(obj, fe, type, az, t, track_id)
            % one dwell: request -> front end -> processor; returns the record and the new time
            if nargin < 6
                track_id = NaN;
            end
            dw = obj.sched.makeDwell(type, az, t, track_id);
            wf = obj.wfm.get(dw.mode);
            out = obj.proc.process(fe.transmitReceive(dw, wf), wf);
            rec = struct('dwell', dw, 'dets', out.dets, 'noise_rise_dB', out.noise_rise_dB, ...
                'strobe_az', out.strobe_az, 'P', out.P, 'hit', false);
            t = t + dw.duration;
        end

        function [frame, t] = runFrame(obj, fe, t)
            frame.t0 = t;
            recs = cell(1, 0);

            % search segment
            beams = obj.sched.nextSearchSegment();
            seg_dets = sigproc.emptyDetections();
            for az = beams
                [rec, t] = obj.executeDwell(fe, 'search', az, t);
                seg_dets = [seg_dets rec.dets]; %#ok<AGROW>
                obj.strobes(end+1,:) = [rec.dwell.t0, az, rec.noise_rise_dB, rec.strobe_az];
                recs{end+1} = rec; %#ok<AGROW>
            end
            keep = 10 * numel(obj.sched.search_az); % bounded history, enough for the strobe logic
            if size(obj.strobes, 1) > keep
                obj.strobes = obj.strobes(end-keep+1:end, :);
            end
            merged = sigproc.mergeBeams(seg_dets, obj.p.proc.merge, obj.hw.dR, obj.hw.beamwidth);
            obj.tm.searchUpdate(merged, beams);

            % track revisits
            [ids, t_last] = obj.tm.confirmedIds();
            sig_bw = zeros(size(ids));
            for i = 1:numel(ids)
                % predicted cross-range uncertainty as a fraction of the beamwidth
                [~, ~, R, P] = obj.tm.predict(ids(i), t);
                sig_bw(i) = sqrt(max(eig(P([1 3],[1 3])))) / max(R, 1) * 180/pi / obj.hw.beamwidth;
            end
            if strcmp(obj.p.sched.revisit, 'none')
                ids = []; % track while scan: no dedicated revisits
            end
            for id = obj.sched.selectRevisits(ids, t - t_last, sig_bw)
                [~, az] = obj.tm.predict(id, t);
                if ~obj.sched.canPoint(az)
                    obj.tm.miss(id);
                    continue
                end
                [rec, t] = obj.executeDwell(fe, 'track', az, t, id);
                rec.hit = obj.tm.trackDwellUpdate(id, rec.dets);
                recs{end+1} = rec; %#ok<AGROW>
            end

            % home-on-jam
            frame.hoj_az = NaN;
            if obj.p.eccm.hoj
                nb = numel(beams);
                ns = numel(obj.sched.search_az);
                obj.hoj.searchUpdate(obj.strobes(end-nb+1:end,:), obj.strobes(max(1, end-ns+1):end,:));
                if obj.hoj.active()
                    t_dw = t;
                    [rec, t] = obj.executeDwell(fe, 'hoj', obj.hoj.predictAz(t), t);
                    obj.hoj.dwellUpdate(t_dw, rec.noise_rise_dB, rec.strobe_az, obj.hw.beamwidth);
                    recs{end+1} = rec;
                    if obj.hoj.active()
                        frame.hoj_az = obj.hoj.predictAz(t);
                    end
                end
            end

            obj.tm.prune();
            frame.t1 = t;
            frame.dwells = [recs{:}];
            frame.search_dets = merged;
        end

        function scan = lastScan(obj)
            % strobe rows of the most recent full search scan
            ns = numel(obj.sched.search_az);
            scan = obj.strobes(max(1, end-ns+1):end, :);
        end
    end
end
