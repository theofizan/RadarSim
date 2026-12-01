classdef Replay < handle
%REPLAY Front end that plays back recorded IQ cubes instead of transmitting.
%   fe = frontend.Replay(cubes)        cell array of cubes (frontend.Recorder.cubes)
%   fe = frontend.Replay('run.mat')    file written by frontend.Recorder.save
%
%   Cubes are served in order. Each request is checked against the recorded dwell (type,
%   beam azimuth, waveform mode); a mismatch means the radar made a different decision than
%   it did during recording, and is an error. With the same parameters the radar's decisions
%   depend only on the IQ it receives, so a replay reproduces the recorded run exactly.

    properties (SetAccess = private)
        cubes
        next = 1
    end

    methods
        function obj = Replay(src)
            if ischar(src) || isstring(src)
                s = load(src, 'cubes');
                src = s.cubes;
            end
            obj.cubes = src;
        end

        function cube = transmitReceive(obj, dwell, ~)
            cube = obj.take(dwell);
        end

        function cube = noiseOnly(obj, dwell, ~)
            cube = obj.take(dwell);
        end

        function n = remaining(obj)
            n = numel(obj.cubes) - obj.next + 1;
        end
    end

    methods (Access = private)
        function cube = take(obj, dwell)
            if obj.next > numel(obj.cubes)
                error('frontend:replayExhausted', 'Recording ended after %d cubes.', numel(obj.cubes));
            end
            cube = obj.cubes{obj.next};
            rec = cube.dwell;
            if ~strcmp(rec.type, dwell.type) || ~strcmp(rec.mode, dwell.mode) || abs(rec.az - dwell.az) > 1e-9
                error('frontend:replayMismatch', ['Dwell %d: recorded %s at %.2f deg (%s), requested ' ...
                    '%s at %.2f deg (%s).'], obj.next, rec.type, rec.az, rec.mode, dwell.type, dwell.az, dwell.mode);
            end
            cube.dwell = dwell;
            obj.next = obj.next + 1;
        end
    end
end
