function [R, az] = xy2polar(x, y)
%XY2POLAR Cartesian (x east, y north) to range and azimuth.
%   [R, az] = util.xy2polar(x, y) or util.xy2polar(p) with p = [x; y].
%   Azimuth is in degrees, measured from +y (boresight) toward +x.
    if nargin == 1
        y = x(2, :);
        x = x(1, :);
    end
    R = hypot(x, y);
    az = atan2d(x, y);
end
