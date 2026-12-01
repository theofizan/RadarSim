classdef Scheduler < handle
%SCHEDULER Radar resource manager: what to point at next and with which waveform.
%   sched = scheduler.Scheduler(p, hw, wfm)
%   az = sched.nextSearchSegment()           next beams of the search raster
%   dw = sched.makeDwell(type, az, t, id)    dwell request ('search', 'track' or 'hoj')
%   dw = sched.makeCalDwell(mode, t)         noise calibration dwell for a waveform mode
%   ok = sched.canPoint(az)                  within the track dwell azimuth limits
%   ids = sched.selectRevisits(ids, age, sig) confirmed tracks to revisit this frame
%
%   Frame layout (run by RadarController): beams_per_segment search beams, then revisit
%   dwells for confirmed tracks, then a home-on-jam dwell if there is a jammer angle track.
%   The search raster steps through search_az in order and wraps around.
%   Revisits ('sched.revisit'): 'frame' revisits every confirmed track every frame;
%   'adaptive' only those whose predicted angle uncertainty exceeds revisit_sigma x beamwidth
%   or that have not been updated for max_revisit_interval, which frees time for search.
%   Either way at most max_track_dwells per frame, stalest first.
%
%   Dwell request (struct)
%     id           running dwell number
%     type         'search', 'track', 'hoj' or 'cal'
%     az           beam azimuth (deg)
%     t0           time of the first pulse (s)
%     mode         waveform mode name
%     freq_offset  carrier offset for this dwell (Hz, frequency agility)
%     track_id     track being revisited (track dwells), else NaN
%     duration     time the dwell occupies (s): the CPI (wf.duration), or sched.dwell_slot if
%                  longer (fixed dwell clock)

    properties (SetAccess = private)
        search_az           % search beam azimuths (deg)
        beams_per_segment
        max_track_az
        max_track_dwells
        revisit             % 'frame' or 'adaptive'
        revisit_sigma       % adaptive threshold (beamwidths)
        max_revisit_interval
        dwell_slot          % fixed dwell clock (s), 0 = back to back
        num_dwells = 0
    end
    properties (Access = private)
        wfm                 % waveform.WaveformManager
        beam = 1            % next search beam index
    end

    methods
        function obj = Scheduler(p, hw, wfm)
            spacing = p.sched.beam_spacing;
            if isempty(spacing)
                spacing = hw.beamwidth;
            end
            sec = p.sched.search_sector;
            obj.search_az = sec(1):spacing:sec(2);
            obj.beams_per_segment = p.sched.beams_per_segment;
            obj.max_track_az = p.sched.max_track_az;
            obj.max_track_dwells = p.sched.max_track_dwells;
            obj.revisit = p.sched.revisit;
            obj.revisit_sigma = p.sched.revisit_sigma;
            obj.max_revisit_interval = p.sched.max_revisit_interval;
            obj.dwell_slot = p.sched.dwell_slot;
            obj.wfm = wfm;
        end

        function az = nextSearchSegment(obj)
            n = numel(obj.search_az);
            idx = mod(obj.beam - 1 + (0:obj.beams_per_segment-1), n) + 1;
            az = obj.search_az(idx);
            obj.beam = mod(idx(end), n) + 1;
        end

        function ids = selectRevisits(obj, ids, age, sig_bw)
            % track revisits for this frame
            %   age     time since each track's last update (s)
            %   sig_bw  predicted angle uncertainty of each track (beamwidths)
            if strcmp(obj.revisit, 'adaptive')
                due = sig_bw > obj.revisit_sigma | age >= obj.max_revisit_interval;
                ids = ids(due);
                age = age(due);
            end
            if numel(ids) > obj.max_track_dwells
                [~, order] = sort(age, 'descend');
                ids = ids(order(1:obj.max_track_dwells));
            end
        end

        function tf = canPoint(obj, az)
            tf = abs(az) <= obj.max_track_az;
        end

        function dw = makeDwell(obj, type, az, t, track_id)
            if nargin < 5
                track_id = NaN;
            end
            wf = obj.wfm.nextForDwell(type);
            obj.num_dwells = obj.num_dwells + 1;
            dw.id = obj.num_dwells;
            dw.type = type;
            dw.az = az;
            dw.t0 = t;
            dw.mode = wf.name;
            dw.freq_offset = obj.wfm.nextChannel();
            dw.track_id = track_id;
            dw.duration = max(wf.duration, obj.dwell_slot); % the CPI is wf.duration
        end

        function dw = makeCalDwell(obj, mode, t)
            % noise calibration dwell for a given waveform mode
            wf = obj.wfm.get(mode);
            obj.num_dwells = obj.num_dwells + 1;
            dw = struct('id', obj.num_dwells, 'type', 'cal', 'az', 0, 't0', t, 'mode', mode, ...
                'freq_offset', 0, 'track_id', NaN, 'duration', max(wf.duration, obj.dwell_slot));
        end
    end
end
