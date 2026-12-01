function [hit, opp, nfalse] = scoreDwell(dets, tr, beam_az, wf, hw, score)
%SCOREDWELL Compare one search dwell's detections with the truth.
%   opp(k)  target k was a detection opportunity: alive, inside the 3 dB beam and in the
%           instrumented range (past the blind zone and the CFAR edge, short of R_max - 1 km)
%   hit(k)  ... and a detection matched it (within score.match_R m and score.match_v m/s,
%           default 75 m and 10 m/s, velocity aliased into
%           the waveform's unambiguous interval)
%   nfalse  detections that match no target (a target beyond R_max seen at its folded
%           range is not counted as false)
    if nargin < 6
        score = struct('match_R', 75, 'match_v', 10);
    end
    n = numel(tr.alive);
    hit = zeros(1, n);
    opp = zeros(1, n);
    used = false(1, numel(dets));
    vu = wf.v_unamb;
    for k = 1:n
        if ~tr.alive(k)
            continue
        end
        p = tr.pos(:,k);
        [R, az] = util.xy2polar(p);
        vc = -dot(p, tr.vel(:,k)) / R;
        vc = mod(vc + vu, 2*vu) - vu;
        dv = abs([dets.vel] - vc);
        dv = min(dv, 2*vu - dv);
        match = abs([dets.R] - mod(R, wf.R_amb)) < score.match_R & dv < score.match_v;
        used = used | match;
        if abs(az - beam_az) <= hw.beamwidth/2 && R > (wf.num_tx * hw.blanking + 30)*wf.dR && R < wf.R_max - min(1e3, 0.1*wf.R_max)
            opp(k) = 1;
            hit(k) = any(match);
        end
    end
    nfalse = sum(~used);
end
