function p = set(p, varargin)
%SET Set parameters by dotted path.
%   p = config.set(p, 'proc.cfar.type', 'OS', 'env.sea_state', 4, ...)
%   Each path must already exist in p (except new modes under waveform.modes).
    if mod(numel(varargin), 2) ~= 0
        error('config:set', 'Parameters must come in ''path'', value pairs.');
    end
    for i = 1:2:numel(varargin)
        path = varargin{i};
        if ~(ischar(path) || isstring(path))
            error('config:set', 'Parameter paths must be text, e.g. ''proc.cfar.type''.');
        end
        parts = strsplit(char(path), '.');
        % build a nested struct for the override and let merge do the checking
        over = varargin{i+1};
        for k = numel(parts):-1:1
            over = struct(parts{k}, {over});
        end
        p = config.merge(p, over);
    end
end
