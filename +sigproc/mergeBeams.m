function dets = mergeBeams(dets, merge, dR, beamwidth)
%MERGEBEAMS Same target seen in neighbouring beams: keep only the strongest report.
%   Two detections are the same target if they are within merge.range_bins x dR in range,
%   merge.vel in closing velocity and merge.beamwidths x beamwidth in azimuth.
    keep = true(1, numel(dets));
    for i = 1:numel(dets)
        for j = i+1:numel(dets)
            same = abs(dets(i).R - dets(j).R) < merge.range_bins*dR && ...
                abs(dets(i).vel - dets(j).vel) < merge.vel && ...
                abs(dets(i).az - dets(j).az) < merge.beamwidths*beamwidth;
            if same
                if dets(i).snr >= dets(j).snr
                    keep(j) = false;
                else
                    keep(i) = false;
                end
            end
        end
    end
    dets = dets(keep);
end
