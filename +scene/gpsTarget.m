function tgt = gpsTarget(gps, origin, boresight, varargin)
%GPSTARGET Truth target from a GPS log, in radar coordinates (field validation).
%   tgt = scene.gpsTarget(gps, [lat0 lon0], boresight, 'name', 'Walker', 'rcs', 0.5, 't0', t0)
%     gps        N x 3 [t lat lon] (s, deg, deg), or a CSV file with those columns (a header
%                row is skipped); t in the same clock as the radar (GPS time or synced)
%     origin     radar antenna position [lat lon] (deg), surveyed
%     boresight  true bearing of the radar's az = 0 (deg clockwise from north), from the
%                corner reflector calibration (docs/field_validation.md, test 2)
%     't0'       radar time of the first dwell in the log's clock: subtracted from t   [0]
%     other options are passed to scene.target (name, rcs, swerling, alt)
%   Local east-north-up on a spherical earth (WGS-84 radii at the origin's latitude), well under
%   GPS error within a few km. The result is a 'waypoints' target, so world.truth and the
%   scoring (metrics.trackScores, metrics.coverage) work on field runs as on simulated ones.
    if ischar(gps) || isstring(gps)
        gps = readmatrix(gps);   % skips a header row
        gps = gps(all(isfinite(gps(:,1:3)), 2), 1:3);
    end
    o = struct('t0', 0);
    keep = true(size(varargin));
    for i = 1:2:numel(varargin)
        if strcmp(varargin{i}, 't0')
            o.t0 = varargin{i+1};
            keep([i i+1]) = false;
        end
    end
    [x, y] = enu(gps(:,2), gps(:,3), origin);
    % rotate east/north into radar x (right of boresight) / y (along boresight)
    b = boresight * pi/180;
    xr = x*cos(b) - y*sin(b);
    yr = x*sin(b) + y*cos(b);
    tgt = scene.target('waypoints', [gps(:,1) - o.t0, xr, yr], varargin{keep});
end

function [e, n] = enu(lat, lon, origin)
    a = 6378137;              % WGS-84
    f = 1/298.257223563;
    e2 = f*(2 - f);
    phi = origin(1) * pi/180;
    Rn = a / sqrt(1 - e2*sin(phi)^2);           % prime vertical radius
    Rm = Rn * (1 - e2) / (1 - e2*sin(phi)^2);   % meridian radius
    n = (lat - origin(1)) * pi/180 * Rm;
    e = (lon - origin(2)) * pi/180 * Rn * cos(phi);
end
