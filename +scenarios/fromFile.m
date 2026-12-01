function scn = fromFile(file)
%FROMFILE Read a scenario from a JSON file.
%   scn = scenarios.fromFile('my_case.json'), or just runScenario('my_case.json').
%
%   The file mirrors a scenario struct. Every target / jammer entry takes the same options as
%   scene.target / scene.jammer, and "params" is merged over config.defaults:
%
%   {
%     "name": "harbour",
%     "description": "Two boats and a helicopter",
%     "targets": [
%       {"name": "Boat1", "path": [[-4000, 6000], [2000, 6000]], "speed": 15, "rcs": 20, "alt": 4},
%       {"name": "Helo", "range": 12000, "az": 10, "speed": 50, "heading": 200, "swerling": 1},
%       {"name": "Late", "waypoints_polar": [[0, 15000, -20], [10, 12000, -10]], "t_on": 3}
%     ],
%     "jammers": [{"type": "SSJ", "host": "Helo", "jnr_dB": 30}],
%     "params": {"env": {"sea_state": 2}, "proc": {"cfar": {"type": "OS"}}, "sim": {"duration": 20}}
%   }
%
%   Matrices are nested arrays (rows of [t, x, y] etc.). "Inf" (as a string) is accepted for
%   t_off, and null for [] (e.g. "sea_state": null for no clutter). New waveform modes under
%   params.waveform.modes are filled with the waveform.mode defaults.
%   See also scenarios.toFile.
    txt = fileread(file);
    try
        s = jsondecode(txt);
    catch err
        error('scenarios:json', 'Could not parse %s: %s', file, err.message);
    end
    [~, base] = fileparts(file);
    scn.name = base;
    if isfield(s, 'name'), scn.name = s.name; end
    scn.description = '';
    if isfield(s, 'description'), scn.description = s.description; end

    scn.targets = [];
    if isfield(s, 'targets')
        list = asCell(s.targets);
        for k = 1:numel(list)
            args = toArgs(list{k});
            try
                t = scene.target(args{:});
            catch err
                error('scenarios:json', '%s: target %d: %s', file, k, err.message);
            end
            if isempty(scn.targets), scn.targets = t; else, scn.targets(end+1, 1) = t; end
        end
    end
    scn.jammers = [];
    if isfield(s, 'jammers')
        list = asCell(s.jammers);
        for k = 1:numel(list)
            args = toArgs(list{k});
            try
                j = scene.jammer(args{:});
            catch err
                error('scenarios:json', '%s: jammer %d: %s', file, k, err.message);
            end
            if isempty(scn.jammers), scn.jammers = j; else, scn.jammers(end+1, 1) = j; end
        end
    end

    scn.params = struct();
    if isfield(s, 'params')
        scn.params = rowVectors(s.params);
        if isfield(scn.params, 'waveform') && isfield(scn.params.waveform, 'modes')
            known = fieldnames(config.defaults().waveform.modes);
            for m = fieldnames(scn.params.waveform.modes)'
                if ~any(strcmp(m{1}, known))
                    args = toArgs(scn.params.waveform.modes.(m{1}));
                    scn.params.waveform.modes.(m{1}) = waveform.mode(args{:});
                end
            end
        end
    end
end

function s = rowVectors(s)
    % JSON arrays decode as columns; parameters such as [range doppler] pairs are rows
    for f = fieldnames(s)'
        v = s.(f{1});
        if isstruct(v) && isscalar(v)
            s.(f{1}) = rowVectors(v);
        elseif isnumeric(v) && iscolumn(v) && numel(v) > 1
            s.(f{1}) = v';
        end
    end
end

function c = asCell(v)
    if iscell(v)
        c = v(:)';
    else
        c = num2cell(v(:)');
    end
end

function args = toArgs(s)
    f = fieldnames(s);
    args = cell(1, 2*numel(f));
    for i = 1:numel(f)
        v = s.(f{i});
        if (ischar(v) || isstring(v)) && any(strcmpi(v, {'Inf', '+Inf'}))
            v = Inf;
        elseif (ischar(v) || isstring(v)) && strcmpi(v, '-Inf')
            v = -Inf;
        elseif isnumeric(v) && iscolumn(v) && numel(v) > 1 && ~any(strcmp(f{i}, {'waypoints', 'path', ...
                'waypoints_polar', 'path_polar'}))
            v = v'; % JSON vectors decode as columns; options like [x y] are rows
        end
        args{2*i-1} = f{i};
        args{2*i} = v;
    end
end
