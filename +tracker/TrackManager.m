classdef TrackManager < handle
%TRACKMANAGER Track initiation, association, confirmation and deletion.
%   tm = tracker.TrackManager(p, hw)
%   tm.searchUpdate(dets, beam_az)   search detections: update tentative tracks, start new ones
%   [x, az, R] = tm.predict(id, t)   predicted state of a track at time t
%   tm.trackDwellUpdate(id, dets)    result of a dedicated track dwell
%   tm.miss(id)                      a revisit that could not be made counts as a miss
%   tm.prune()                       delete tracks with too many misses
%   ids = tm.confirmedIds()
%
%   Filter: constant velocity Kalman filter in x/y, monopulse range/azimuth converted to x/y.
%   Initiation: every search detection outside an existing gate starts a tentative track
%   (radial velocity from Doppler, cross range velocity unknown); confirm_hits associated
%   detections confirm it. Confirmed tracks are then maintained only by their own track
%   dwells; search detections inside a confirmed track's gate are ignored. Nearest neighbour
%   association in a chi-square gate.
%
%   Track struct: id, x [x vx y vy], P, t, hits, misses, confirmed, t_confirmed, and hist,
%   one row [t x vx y vy confirmed] per update.
%
%   Ref: [Blackman99], [BarShalom01] (docs/references.md)

    properties (SetAccess = private)
        tracks      % active tracks
        dead        % deleted tracks
        next_id = 1
    end
    properties (Access = private)
        cfg         % p.track
        beamwidth
        km
    end

    methods
        function obj = TrackManager(p, hw)
            obj.cfg = p.track;
            obj.beamwidth = hw.beamwidth;
            obj.km = hw.km;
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
                for k = 1:numel(obj.tracks)
                    d2 = tracker.gateDistance(tracker.kfPredict(obj.tracks(k), d.t, c.q), z, Rm);
                    if d2 < c.gate
                        if obj.tracks(k).confirmed
                            skip = true; % left to the track dwells
                        elseif ~used(k) && d2 < best_d2
                            best = k;
                            best_d2 = d2;
                        end
                    end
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
                if obj.tracks(k).confirmed || used(k)
                    continue
                end
                [~, az] = util.xy2polar(obj.tracks(k).x(1), obj.tracks(k).x(3));
                if any(abs(az - beam_az) <= obj.beamwidth/2)
                    obj.tracks(k).misses = obj.tracks(k).misses + 1;
                end
            end
        end

        function [x, az, R] = predict(obj, id, t)
            trk = tracker.kfPredict(obj.tracks(obj.index(id)), t, obj.cfg.q);
            x = trk.x;
            [R, az] = util.xy2polar(x(1), x(3));
        end

        function hit = trackDwellUpdate(obj, id, dets)
            k = obj.index(id);
            trk = obj.tracks(k);
            best = 0;
            best_d2 = obj.cfg.gate;
            for j = 1:numel(dets)
                [z, Rm] = obj.measurement(dets(j));
                d2 = tracker.gateDistance(tracker.kfPredict(trk, dets(j).t, obj.cfg.q), z, Rm);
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

        function trk = correct(obj, trk, t, z, Rm)
            trk = tracker.kfUpdate(tracker.kfPredict(trk, t, obj.cfg.q), z, Rm);
            trk.hits = trk.hits + 1;
            trk.misses = 0;
            trk.hist(end+1,:) = [trk.t trk.x' trk.confirmed];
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
            trk.hist = [d.t trk.x' 0];
            obj.next_id = obj.next_id + 1;
        end
    end

    methods (Static)
        function t = emptyTracks()
            t = struct('id', {}, 'x', {}, 'P', {}, 't', {}, 'hits', {}, 'misses', {}, ...
                'confirmed', {}, 't_confirmed', {}, 'hist', {});
        end
    end
end
