function tgt = target(varargin)
%TARGET Define a target for a scenario.
%   tgt = scene.target('name', 'T1', 'range', 14e3, 'az', -20, 'vel', [26 -75], 'rcs', 2)
%
%   Position (pick one)
%     'range', R, 'az', az        initial range (m) and azimuth (deg from +y toward +x)
%     'pos', [x y]                initial position (m), x east, y north
%   Motion (pick one, default stationary)
%     'vel', [vx vy]              constant velocity (m/s)
%     'speed', s, 'heading', h    ground speed (m/s) and course (deg, same convention as az)
%     'waypoints', [t x y; ...]   straight legs through timed points (s, m, m)
%     'waypoints_polar', [t R az; ...]  the same with points in range (m) and azimuth (deg)
%     'path', [x y; ...], 'speed', s   legs through points at constant speed, from t = 0
%     'path_polar', [R az; ...], 'speed', s   the same with points in range and azimuth
%   Before the first waypoint the target waits there; after the last it keeps its final velocity.
%   Other
%     'alt'          altitude (m), used for sea multipath                       [100]
%     'rcs'          mean radar cross section (m^2)                             [1]
%     'swerling'     RCS fluctuation: 0 steady, 1/3 per dwell, 2/4 per pulse     [0]
%     't_on','t_off' time window in which the target exists (s)                 [0, Inf]
%     'name'         label used in plots and results                          [T1, T2, ...]
    o = struct('name', '', 'range', [], 'az', [], 'pos', [], 'vel', [], 'speed', [], 'heading', [], ...
        'waypoints', [], 'path', [], 'waypoints_polar', [], 'path_polar', [], ...
        'alt', 100, 'rcs', 1, 'swerling', 0, 't_on', 0, 't_off', Inf);
    o = scene.parseOptions(o, varargin, 'scene:target');
    if ~isempty(o.waypoints_polar)
        o.waypoints = [o.waypoints_polar(:,1), util.polar2xy(o.waypoints_polar(:,2), o.waypoints_polar(:,3))'];
    end
    if ~isempty(o.path_polar)
        o.path = util.polar2xy(o.path_polar(:,1), o.path_polar(:,2))';
    end

    tgt.name = char(o.name);
    tgt.alt = o.alt;
    tgt.rcs = o.rcs;
    tgt.swerling = o.swerling;
    tgt.t_on = o.t_on;
    tgt.t_off = o.t_off;
    tgt.wp = [];
    if ~isscalar(o.swerling) || ~any(o.swerling == 0:4)
        error('scene:target', 'swerling must be 0, 1, 2, 3 or 4.');
    end
    if o.rcs < 0
        error('scene:target', 'rcs must be non-negative.');
    end

    if ~isempty(o.path)
        if isempty(o.speed) || o.speed <= 0
            error('scene:target', '''path'' needs a positive ''speed''.');
        end
        d = [0; cumsum(hypot(diff(o.path(:,1)), diff(o.path(:,2))))];
        o.waypoints = [d / o.speed, o.path(:,1:2)];
    end
    if ~isempty(o.waypoints)
        wp = sortrows(o.waypoints, 1);
        if size(wp, 1) < 2 || size(wp, 2) ~= 3
            error('scene:target', '''waypoints'' must be at least two [t x y] rows.');
        end
        if any(diff(wp(:,1)) <= 0)
            error('scene:target', 'Waypoint times must be strictly increasing.');
        end
        tgt.wp = wp;
        tgt.pos0 = wp(1, 2:3)';
        tgt.vel = (wp(2, 2:3) - wp(1, 2:3))' / (wp(2,1) - wp(1,1));
        return
    end

    if ~isempty(o.pos)
        tgt.pos0 = o.pos(:);
    elseif ~isempty(o.range) && ~isempty(o.az)
        tgt.pos0 = util.polar2xy(o.range, o.az);
    else
        error('scene:target', 'Give the position as ''range'' + ''az'', ''pos'', ''waypoints'' or ''path''.');
    end
    if ~isempty(o.vel)
        tgt.vel = o.vel(:);
    elseif ~isempty(o.speed)
        if isempty(o.heading)
            error('scene:target', '''speed'' needs a ''heading'' (deg).');
        end
        tgt.vel = o.speed * [sind(o.heading); cosd(o.heading)];
    else
        tgt.vel = [0; 0];
    end
end
