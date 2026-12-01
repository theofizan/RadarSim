function cubes = loadRecording(dir_name, lsb)
%LOADRECORDING Read recorded dwells (.npy + .cfg, as the C++ radar or export_golden writes).
%   cubes = frontend.loadRecording(dir)          ADC codes as recorded
%   cubes = frontend.loadRecording(dir, lsb)     scaled to volts / simulation units: x lsb
%   fe = frontend.Replay(cubes)                  then run the MATLAB radar on field data
%
%   The directory holds, for k = 1, 2, ...:
%     dwell<k>.cfg        the dwell request (id, type, az, t0, mode, freq_offset, track_id,
%                         duration), key-value lines (config.toText)
%     dwell<k>_sum.npy    int16 (pulses, samples, 2): I and Q of the sum channel
%     dwell<k>_del.npy    the difference channel
%   The cubes come back as frontend.Recorder does (fields sum, del, aux, dwell), in order.
%   Scale does not matter to the processor (CFAR, monopulse and the noise rise are ratios);
%   keep the same scale for the calibration dwells and the rest.
    if nargin < 2
        lsb = 1;
    end
    cubes = {};
    for k = 1:1e7
        base = fullfile(dir_name, sprintf('dwell%d', k));
        if ~isfile([base '.cfg'])
            break
        end
        m = config.fromText([base '.cfg']);
        dw = struct('id', m.id, 'type', char(m.type), 'az', m.az, 't0', m.t0, 'mode', char(m.mode), ...
            'freq_offset', field(m, 'freq_offset', 0), 'track_id', field(m, 'track_id', NaN), ...
            'duration', m.duration);
        cubes{end+1} = struct('sum', iq([base '_sum.npy']) * lsb, 'del', iq([base '_del.npy']) * lsb, ...
            'aux', [], 'dwell', dw); %#ok<AGROW>
    end
    if isempty(cubes)
        error('frontend:loadRecording', 'No dwell1.cfg in %s.', dir_name);
    end
end

function X = iq(file)
    A = util.readNpy(file);
    X = complex(double(A(:,:,1)), double(A(:,:,2)));
end

function v = field(s, name, default)
    v = default;
    if isfield(s, name) && ~isempty(s.(name))
        v = s.(name);
    end
end
