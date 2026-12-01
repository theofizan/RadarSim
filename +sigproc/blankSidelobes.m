function [ri, di] = blankSidelobes(ri, di, P, psl_range, psl_doppler, range_extent, margin) %#codegen
%BLANKSIDELOBES Drop detections that are range or Doppler sidelobes of a stronger one.
%   A detection is dropped if a stronger one sits within range_extent bins in range (and +/-1
%   Doppler bin) and it is weaker than margin x psl_range x that peak, or within +/-1 range bin
%   and weaker than margin x psl_doppler x that peak.
    M = size(P, 2);
    pk = P(sub2ind(size(P), ri, di));
    keep = true(size(ri));
    for j = 1:numel(ri)
        for i = 1:numel(ri)
            if pk(i) <= pk(j)
                continue
            end
            dd = abs(mod(di(j) - di(i) + M/2, M) - M/2);
            dr = abs(ri(j) - ri(i));
            range_sl = dd <= 1 && dr <= range_extent && pk(j) < margin*psl_range*pk(i);
            dop_sl = dr <= 1 && pk(j) < margin*psl_doppler*pk(i);
            if range_sl || dop_sl
                keep(j) = false;
                break
            end
        end
    end
    ri = ri(keep);
    di = di(keep);
end
