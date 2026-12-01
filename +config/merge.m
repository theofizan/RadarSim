function p = merge(p, over, prefix)
%MERGE Recursively overlay the fields of OVER onto P.
%   p = config.merge(p, over) copies every field of over into p, descending into
%   nested structs so a partial override only changes what it names. A field that
%   does not exist in p is an error (it is almost always a typo), except under
%   p.waveform.modes, where new modes may be added.
    if nargin < 3
        prefix = '';
    end
    if isempty(over)
        return
    end
    for f = fieldnames(over)'
        name = f{1};
        path = strjoin({prefix, name}, '.');
        if path(1) == '.'
            path = path(2:end);
        end
        if ~isfield(p, name)
            if ~config.isOpen(prefix)
                error('config:unknownField', 'Unknown parameter ''%s''.%s', path, suggest(p, name));
            end
            p.(name) = over.(name);
        elseif isstruct(p.(name)) && isscalar(p.(name)) && isstruct(over.(name)) && isscalar(over.(name))
            p.(name) = config.merge(p.(name), over.(name), path);
        else
            p.(name) = over.(name);
        end
    end
end

function s = suggest(p, name)
    % closest existing field name, to help with typos
    s = '';
    names = fieldnames(p);
    if isempty(names)
        return
    end
    d = cellfun(@(n) editDistance(lower(n), lower(name)), names);
    [dmin, i] = min(d);
    if dmin <= max(2, round(numel(name)/3))
        s = sprintf(' Did you mean ''%s''?', names{i});
    else
        s = sprintf(' Valid fields here: %s.', strjoin(names, ', '));
    end
end

function d = editDistance(a, b)
    % Levenshtein distance
    m = numel(a); n = numel(b);
    D = zeros(m+1, n+1);
    D(:,1) = 0:m;
    D(1,:) = 0:n;
    for i = 1:m
        for j = 1:n
            D(i+1,j+1) = min([D(i,j+1) + 1, D(i+1,j) + 1, D(i,j) + (a(i) ~= b(j))]);
        end
    end
    d = D(end, end);
end
