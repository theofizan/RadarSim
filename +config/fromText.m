function s = fromText(file)
%FROMTEXT Read a "key value" parameter file (config.toText format) into a nested struct.
%   s = config.fromText('radar.cfg')
%   Dotted keys become nested fields (proc.cfar.type -> s.proc.cfar.type). A value made only
%   of numbers (Inf and NaN included) becomes a numeric row, anything else text; a key with
%   no value becomes []. Lines starting with # are skipped. Matrices come back as rows (the
%   file does not keep their shape); hw.ant.cal is reshaped with hw.ant.cal_rows.
%
%   Used to read the dwell records of radio recordings (frontend.loadRecording) and to check
%   a configuration written for the C++ radar against the MATLAB one.
    txt = fileread(file);
    s = struct();
    for line = splitlines(string(txt))'
        l = strtrim(line);
        if l == "" || startsWith(l, "#")
            continue
        end
        parts = regexp(char(l), '^(\S+)\s*(.*)$', 'tokens', 'once');
        key = parts{1};
        val = strtrim(parts{2});
        if isempty(val)
            v = [];
        else
            num = str2double(strsplit(val));
            if all(~isnan(num) | strcmpi(strsplit(val), 'nan'))
                v = num;
            else
                v = val;
            end
        end
        path = strsplit(key, '.');
        s = setfield(s, path{:}, v);   % dotted path of any depth
    end
    if isfield(s, 'hw') && isfield(s.hw, 'ant') && isfield(s.hw.ant, 'cal_rows')
        s.hw.ant.cal = reshape(s.hw.ant.cal, [], s.hw.ant.cal_rows)';
    end
end
