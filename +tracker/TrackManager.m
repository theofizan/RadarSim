classdef TrackManager < handle
%TRACKMANAGER Track initiation, association, confirmation and deletion.
%   tm = tracker.TrackManager(p, hw)
%   tm.searchUpdate(dets, beam_az)   search detections: update tentative tracks, start new ones
%   [x, az, R, P] = tm.predict(id, t)  predicted state and covariance of a track at time t
%   tm.trackDwellUpdate(id, dets)    result of a dedicated track dwell
%   tm.miss(id)                      a revisit that could not be made counts as a miss
%   tm.prune()                       delete tracks with too many misses
%   ids = tm.confirmedIds()
%
%   Filter (track.filter): 'cv', a constant velocity Kalman filter in x/y with process noise
%   track.q; or 'imm', an interacting multiple model of two constant velocity models (q and
%   track.imm_q_high) that follows maneuvers without the noise of a high q on straight legs.
%   Measurements: monopulse range/azimuth converted to x/y.
%   Initiation: every search detection outside an existing gate starts a tentative track
%   (radial velocity from Doppler, cross range velocity unknown); confirm_hits associated
%   detections confirm it. Confirmed tracks are then maintained only by their own track
%   dwells; search detections inside a confirmed track's gate are ignored. Nearest neighbor
%   association in a chi-square gate.
%
%   Track struct: id, x [x vx y vy], P, t, hits, misses, confirmed, t_confirmed, imm (model
%   states and probabilities, 'imm' filter only), and hist, one row
%   [t x vx y vy confirmed p_maneuver] per update (p_maneuver NaN for 'cv').
%
%   Ref: [Blackman99], [BarShalom01] ch. 6 and 11 (docs/references.md)

    properties (SetAccess = private)
        tracks      % active tracks
        dead        % deleted tracks
        next_id = 1
    end
    properties (Access = private)
        cfg         % p.track
        beamwidth
        km
        imm_q       % process noise of each IMM model
        imm_Pt      % IMM mode transition matrix
        tws         % track-while-scan: search detections also update confirmed tracks
    end

    methods
        function obj = TrackManager(p, hw)
            obj.cfg = p.track;
            obj.beamwidth = hw.beamwidth;
            obj.km = hw.km;
            obj.imm_q = [p.track.q, p.track.imm_q_high];
            obj.tws = strcmp(p.sched.revisit, 'none');
            s = p.track.imm_switch;
            obj.imm_Pt = [1-s(1) s(1); s(2) 1-s(2)];
            obj.tracks = tracker.TrackManager.emptyTracks();
            obj.dead = obj.tracks;
        end

        function searchUpdate(obj, dets, beam_az)
            % beam_az: azimuths searched since the last call, so tentative tracks inside them
            % that got nothing count a miss
            c = obj.cfg;
            used = false(1, numel(obj.tracks));
            if ~isempty(dets)
                [~, order] = sort([dets.t]);
                dets = dets(order);
            end
            for d = dets
                [z, Rm] = obj.measurement(d);
                skip = false;
                best = 0;
                best_d2 = c.gate;
                best_conf = false;
                for k = 1:numel(obj.tracks)
                    d2 = tracker.gateDistance(obj.predictTrack(obj.tracks(k), d.t), z, Rm);
                    if d2 >= c.gate
                        continue
                    end
                    conf = obj.tracks(k).confirmed;
                    if conf && (~obj.tws || used(k))
                        skip = true; % left to the track dwells (or already updated this scan)
                    elseif ~used(k) && ((conf && ~best_conf) || (conf == best_conf && d2 < best_d2))
                        best = k;    % confirmed tracks first, then the nearest
                        best_d2 = d2;
                        best_conf = conf;
                    end
                end
                if best_conf
                    skip = false;
                end
                if skip
                    continue
                end
                if best > 0
                    trk = obj.correct(obj.tracks(best), d.t, z, Rm);
                    if ~trk.confirmed && trk.hits >= c.confirm_hits
                        trk.confirmed = true;
                        trk.t_confirmed = d.t;
                        trk.hist(end,6) = 1;
                    end
                    obj.tracks(best) = trk;
                    used(best) = true;
                else
                    obj.tracks(end+1) = obj.initiate(d, z, Rm);
                    used(end+1) = true; %#ok<AGROW>
                end
            end

            for k = 1:numel(obj.tracks)
                if used(k) || (obj.tracks(k).confirmed && ~obj.tws)
                    continue
                end
                [~, az] = util.xy2polar(obj.tracks(k).x(1), obj.tracks(k).x(3));
                if any(abs(az - beam_az) <= obj.beamwidth/2)
                    obj.tracks(k).misses = obj.tracks(k).misses + 1;
                end
            end
        end

        function [x, az, R, P] = predict(obj, id, t)
            trk = obj.predictTrack(obj.tracks(obj.index(id)), t);
            x = trk.x;
            P = trk.P;
            [R, az] = util.xy2polar(x(1), x(3));
        end

        function hit = trackDwellUpdate(obj, id, dets)
            k = obj.index(id);
            trk = obj.tracks(k);
            best = 0;
            best_d2 = obj.cfg.gate;
            for j = 1:numel(dets)
                [z, Rm] = obj.measurement(dets(j));
                d2 = tracker.gateDistance(obj.predictTrack(trk, dets(j).t), z, Rm);
                if d2 < best_d2
                    best = j;
                    best_d2 = d2;
                end
            end
            hit = best > 0;
            if hit
                [z, Rm] = obj.measurement(dets(best));
                obj.tracks(k) = obj.correct(trk, dets(best).t, z, Rm);
            else
                obj.tracks(k).misses = obj.tracks(k).misses + 1;
            end
        end

        function miss(obj, id)
            k = obj.index(id);
            obj.tracks(k).misses = obj.tracks(k).misses + 1;
        end

        function prune(obj)
            c = obj.cfg;
            m = [obj.tracks.misses];
            conf = [obj.tracks.confirmed];
            gone = (conf & m >= c.max_miss_confirmed) | (~conf & m >= c.max_miss_tentative);
            obj.dead = [obj.dead obj.tracks(gone)];
            obj.tracks(gone) = [];
            if numel(obj.dead) > c.keep_deleted
                obj.dead = obj.dead(end-c.keep_deleted+1:end);
            end
        end

        function [ids, t_last] = confirmedIds(obj)
            % ids of confirmed tracks and the time of each one's last update
            conf = obj.tracks([obj.tracks.confirmed]);
            ids = [conf.id];
            t_last = [conf.t];
        end

        function trks = allTracks(obj)
            trks = [obj.tracks obj.dead];
        end

        function trks = displayTracks(obj)
            % active tracks plus deleted ones that were confirmed at some point
            was_conf = arrayfun(@(t) any(t.hist(:,6)), obj.dead);
            trks = [obj.tracks obj.dead(was_conf)];
        end
    end

    methods (Access = private)
        function k = index(obj, id)
            k = find([obj.tracks.id] == id, 1);
            if isempty(k)
                error('tracker:unknownTrack', 'No active track %d.', id);
            end
        end

        function [z, Rm] = measurement(obj, d)
            s_az = tracker.azimuthSigma(d.snr, obj.beamwidth, obj.km, obj.cfg.min_sigma_az);
            [z, Rm] = tracker.polarMeasurement(d.R, d.az, obj.cfg.sigma_R, s_az);
        end

        function trk = predictTrack(obj, trk, t)
            if isempty(trk.imm)
                trk = tracker.kfPredict(trk, t, obj.cfg.q);
            else
                trk = tracker.immPredict(trk, t, obj.imm_q, obj.imm_Pt);
            end
        end

        function trk = correct(obj, trk, t, z, Rm)
            trk = obj.predictTrack(trk, t);
            if isempty(trk.imm)
                trk = tracker.kfUpdate(trk, z, Rm);
                p_man = NaN;
            else
                trk = tracker.immUpdate(trk, z, Rm);
                p_man = trk.imm.mu(2);
            end
            trk.hits = trk.hits + 1;
            trk.misses = 0;
            trk.hist(end+1,:) = [trk.t trk.x' trk.confirmed p_man];
        end

        function trk = initiate(obj, d, z, Rm)
            % radial velocity from Doppler, cross range velocity unknown
            range_rate = -d.vel * obj.cfg.doppler_init;
            trk.id = obj.next_id;
            trk.x = [z(1); range_rate*sind(d.az); z(2); range_rate*cosd(d.az)];
            trk.P = zeros(4);
            trk.P([1 3],[1 3]) = Rm;
            trk.P(2,2) = obj.cfg.init_vel_sigma^2;
            trk.P(4,4) = obj.cfg.init_vel_sigma^2;
            trk.t = d.t;
            trk.hits = 1;
            trk.misses = 0;
            trk.confirmed = false;
            trk.t_confirmed = NaN;
            trk.imm = [];
            p_man = NaN;
            if strcmp(obj.cfg.filter, 'imm')
                p_man = 0.2;
                trk.imm = struct('x', [trk.x trk.x], 'P', cat(3, trk.P, trk.P), ...
                    'mu', [1-p_man; p_man], 'c', [1-p_man; p_man]);
            end
            trk.hist = [d.t trk.x' 0 p_man];
            obj.next_id = obj.next_id + 1;
        end
    end

    methods (Static)
        function t = emptyTracks()
            t = struct('id', {}, 'x', {}, 'P', {}, 't', {}, 'hits', {}, 'misses', {}, ...
                'confirmed', {}, 't_confirmed', {}, 'imm', {}, 'hist', {});
        end
    end
end
