function j = jammer(varargin)
%JAMMER Define a spot noise jammer for a scenario.
%   j = scene.jammer('type', 'SSJ', 'host', 'T2', 'erp', 1)
%   j = scene.jammer('type', 'SOJ', 'pos', [0 45e3], 'jnr_dB', 60)
%
%   Options
%     'type'    'SSJ' self screening (rides on a target) or 'SOJ' stand-off      ['SOJ']
%     'host'    SSJ: name of the target carrying it
%     'pos'     SOJ: position [x y] (m)                                         [[0 45e3]]
%     'vel'     SOJ: velocity [vx vy] (m/s)                                     [[0 0]]
%     'erp'     effective radiated power toward the radar (W)                   [1]
%     'jnr_dB'  instead of erp: jam-to-noise density in the jammer band, radar mainlobe,
%               jammer at 20 km (dB). With the default radar 40 dB is about 1 W.
%     'Bj'      spot bandwidth (Hz)                                             [5e6]
%     'fj'      spot centre relative to the radar's nominal carrier (Hz)        [0]
%     'name'    label                                                           [J1, J2, ...]
    o = struct('name', '', 'type', 'SOJ', 'host', '', 'pos', [0 45e3], 'vel', [0 0], 'erp', 1, ...
        'jnr_dB', [], 'Bj', 5e6, 'fj', 0);
    o = scene.parseOptions(o, varargin, 'scene:jammer');
    if ~any(strcmp(o.type, {'SSJ', 'SOJ'}))
        error('scene:jammer', 'type must be ''SSJ'' or ''SOJ''.');
    end
    if strcmp(o.type, 'SSJ') && isempty(o.host)
        error('scene:jammer', 'An SSJ needs a ''host'' target name.');
    end
    j.name = char(o.name);
    j.type = o.type;
    j.host = char(o.host);
    j.pos0 = o.pos(:);
    j.vel = o.vel(:);
    j.erp = o.erp;
    j.jnr_dB = o.jnr_dB;
    j.Bj = o.Bj;
    j.fj = o.fj;
end
