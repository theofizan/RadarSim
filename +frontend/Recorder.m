classdef Recorder < handle
%RECORDER Front end wrapper that keeps a copy of every IQ cube it passes through.
%   rec = frontend.Recorder(fe)       fe: any front end (e.g. scene.Scene)
%   ctrl.calibrate(rec); ctrl.runFrame(rec, t) ...
%   rec.save('run.mat')               cubes + dwell requests, replay with frontend.Replay
%   rec.clear()                       drop the cubes recorded so far (long runs)
%
%   The radar side only ever calls transmitReceive and noiseOnly, so recording here
%   captures everything it saw: what a hardware data recorder after the ADC would store.

    properties (SetAccess = private)
        fe              % wrapped front end
        cubes = {}      % IQ cubes in the order they were requested
    end

    methods
        function obj = Recorder(fe)
            obj.fe = fe;
        end

        function cube = transmitReceive(obj, dwell, wf)
            cube = obj.fe.transmitReceive(dwell, wf);
            obj.cubes{end+1} = cube;
        end

        function cube = noiseOnly(obj, dwell, wf)
            cube = obj.fe.noiseOnly(dwell, wf);
            obj.cubes{end+1} = cube;
        end

        function clear(obj)
            obj.cubes = {};
        end

        function save(obj, file)
            cubes = obj.cubes; %#ok<PROPLC>
            save(file, 'cubes', '-v7.3');
        end
    end
end
