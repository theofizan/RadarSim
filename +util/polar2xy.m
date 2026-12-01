function p = polar2xy(R, az)
%POLAR2XY Range and azimuth (deg from +y toward +x) to [x; y].
    p = [R(:)' .* sind(az(:)'); R(:)' .* cosd(az(:)')];
end
