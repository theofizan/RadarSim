function txt = toText(p, file, hw)
%TOTEXT Flat "key value" text form of a parameter set, for the C++ port and the radio.
%   config.toText(p, 'radar.cfg')        write p (from config.build) to a file
%   config.toText(p, 'radar.cfg', hw)    also write the derived hardware the processor needs
%   txt = config.toText(p)               the text only
%
%   One line per field, named by its dotted path as in MATLAB (radar.fs, proc.cfar.type,
%   waveform.modes.search.tau), so the C++ side (cpp/include/radarsim/config.hpp) uses the
%   same names as config.defaults. Values:
%     numbers and logicals   space separated, row-major for matrices (%.17g, Inf/NaN as text)
%     text                   as is (single line)
%     empty                  key alone, no value
%   Cell arrays and anything else are skipped. With hw: hw.c, hw.fc, hw.lambda, hw.fs, hw.dR,
%   hw.beamwidth, hw.km, hw.blanking, and hw.ant.cal (rows [scan bw km], written row-major
%   with hw.ant.cal_rows).
%
%   Lines starting with # are comments.
    lines = {sprintf('# RadarSim parameters (config.toText), %s', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm')))};
    lines = walk(p, '', lines);
    if nargin >= 3 && ~isempty(hw)
        lines{end+1} = '# derived hardware (config.derive)';
        h = struct('c', hw.c, 'fc', hw.fc, 'lambda', hw.lambda, 'fs', hw.fs, 'dR', hw.dR, ...
            'beamwidth', hw.beamwidth, 'km', hw.km, 'blanking', hw.blanking);
        lines = walk(h, 'hw', lines);
        lines{end+1} = sprintf('hw.ant.cal_rows %d', size(hw.ant.cal, 1));
        lines{end+1} = ['hw.ant.cal ' numText(hw.ant.cal)];
    end
    txt = strjoin(lines, newline);
    if nargin >= 2 && ~isempty(file)
        fid = fopen(file, 'w');
        if fid < 0
            error('config:toText', 'Cannot write %s.', file);
        end
        fprintf(fid, '%s\n', txt);
        fclose(fid);
    end
end

function lines = walk(s, prefix, lines)
    for f = fieldnames(s)'
        key = f{1};
        if ~isempty(prefix)
            key = [prefix '.' f{1}];
        end
        v = s.(f{1});
        if isstruct(v) && isscalar(v)
            lines = walk(v, key, lines);
        elseif ischar(v) || isstring(v)
            lines{end+1} = strtrim([key ' ' char(v)]); %#ok<AGROW>
        elseif isnumeric(v) || islogical(v)
            lines{end+1} = strtrim([key ' ' numText(v)]); %#ok<AGROW>
        end
    end
end

function t = numText(v)
    v = double(v.');   % row-major
    t = strjoin(arrayfun(@(x) sprintf('%.17g', x), v(:)', 'UniformOutput', false), ' ');
end
