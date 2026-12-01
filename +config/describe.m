function T = describe(p, filter)
%DESCRIBE List every parameter as a dotted path and its value.
%   config.describe()              all defaults
%   config.describe(p)             a resolved parameter set (e.g. res.p from runScenario)
%   config.describe(p, 'cfar')     only paths containing 'cfar'
%   T = config.describe(...)       as a table instead of printing
%   The paths are exactly what runScenario and config.set accept as overrides.
    if nargin < 1 || isempty(p)
        p = config.defaults();
    end
    if nargin < 2
        filter = '';
    end
    [paths, vals] = flatten(p, '');
    keep = contains(paths, filter, 'IgnoreCase', true);
    paths = paths(keep);
    vals = vals(keep);
    if nargout > 0
        T = table(paths, vals, 'VariableNames', {'Parameter', 'Value'});
        return
    end
    w = max(cellfun(@numel, paths));
    for k = 1:numel(paths)
        fprintf('  %-*s  %s\n', w, paths{k}, vals{k});
    end
end

function [paths, vals] = flatten(s, prefix)
    paths = {};
    vals = {};
    for f = fieldnames(s)'
        v = s.(f{1});
        path = [prefix f{1}];
        if isstruct(v) && isscalar(v)
            [pp, vv] = flatten(v, [path '.']);
            paths = [paths; pp]; %#ok<AGROW>
            vals = [vals; vv]; %#ok<AGROW>
        else
            paths{end+1, 1} = path; %#ok<AGROW>
            vals{end+1, 1} = show(v); %#ok<AGROW>
        end
    end
end

function s = show(v)
    if ischar(v) || isstring(v)
        s = ['''' char(v) ''''];
    elseif iscell(v)
        s = ['{' strjoin(cellfun(@show, v, 'UniformOutput', false), ', ') '}'];
    elseif isempty(v)
        s = '[]';
    elseif islogical(v) && isscalar(v)
        s = mat2str(v);
    elseif isnumeric(v)
        s = mat2str(v, 6);
    else
        s = ['<' class(v) '>'];
    end
end
