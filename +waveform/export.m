function x = export(wf, file, varargin)
%EXPORT Write a waveform mode's transmit samples for an SDR or arbitrary waveform generator.
%   x = waveform.export(wf, file)                 one PRI: the pulse then zeros (complex)
%   x = waveform.export(wf, file, 'Name', value)
%     'span'     'pulse' (the pulse alone), 'pri' (one PRI, default) or 'dwell' (M PRIs)
%     'format'   'int16' interleaved I/Q (default), 'float32' interleaved I/Q, or 'mat'
%     'scale'    peak amplitude as a fraction of full scale (default 0.9)
%   Returns the complex samples written (before integer scaling). Sample rate is wf.fs.
%   file = '' only returns the samples.
%
%   Example: send the search mode to a 12.5 MS/s SDR as int16 I/Q
%     [p, scn] = config.build('baseline'); hw = config.derive(p);
%     wf = waveform.design(p.waveform.modes.search, hw, 'search');
%     waveform.export(wf, 'search_pri.iq');
    o = struct('span', 'pri', 'format', 'int16', 'scale', 0.9);
    for i = 1:2:numel(varargin)
        if ~isfield(o, varargin{i})
            error('waveform:export', 'Unknown option ''%s''.', varargin{i});
        end
        o.(varargin{i}) = varargin{i+1};
    end
    switch o.span
        case 'pulse'
            x = wf.tx;
        case 'pri'
            x = [wf.tx, zeros(1, wf.num_samples - wf.num_tx)];
        case 'dwell'
            x = repmat([wf.tx, zeros(1, wf.num_samples - wf.num_tx)], 1, wf.M);
        otherwise
            error('waveform:export', 'span must be ''pulse'', ''pri'' or ''dwell''.');
    end
    if isempty(file)
        return
    end
    x_scaled = o.scale * x / max(abs(x));
    switch o.format
        case 'int16'
            v = round(32767 * [real(x_scaled); imag(x_scaled)]);
            fid = fopen(file, 'w');
            fwrite(fid, v(:), 'int16');
            fclose(fid);
        case 'float32'
            v = [real(x_scaled); imag(x_scaled)];
            fid = fopen(file, 'w');
            fwrite(fid, v(:), 'float32');
            fclose(fid);
        case 'mat'
            fs = wf.fs; PRF = wf.PRF; pulses = wf.M; mode = wf.mode; samples = x_scaled; %#ok<NASGU>
            save(file, 'samples', 'fs', 'PRF', 'pulses', 'mode');
        otherwise
            error('waveform:export', 'format must be ''int16'', ''float32'' or ''mat''.');
    end
end
