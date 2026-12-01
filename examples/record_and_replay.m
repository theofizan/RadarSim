%% Record and replay IQ
% Demonstrates the front end boundary that a hardware implementation would plug into.
% 1. Run the radar against the simulated scene, recording every IQ cube it receives.
% 2. Build a fresh radar and drive it from the recording instead of the scene.
% 3. Check that it makes the same decisions and ends with identical tracks.
% Swap frontend.Replay for a hardware driver with the same two methods
% (transmitReceive, noiseOnly) and the radar runs on real data.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

[p, scn] = config.build('crossing', 'sim.duration', 3); % IQ is ~400 MB per simulated second
hw = config.derive(p);

% --- record
rng(p.sim.seed);
ctrl = RadarController(p, hw);
world = scene.Scene(p, scn, hw, ctrl.wfm.minRangeRes());
rec = frontend.Recorder(world);
ctrl.calibrate(rec);
t = 0;
while t < p.sim.duration
    [~, t] = ctrl.runFrame(rec, t);
end
tracks_live = ctrl.tm.allTracks();
fprintf('Recorded %d IQ cubes (%.0f MB)\n', numel(rec.cubes), ...
    sum(cellfun(@(c) numel(c.sum) + numel(c.del), rec.cubes)) * 16 / 1e6);

% --- replay into a brand new radar, no scene at all
ctrl2 = RadarController(p, hw);
fe = frontend.Replay(rec.cubes);
ctrl2.calibrate(fe);
t = 0;
while t < p.sim.duration
    [~, t] = ctrl2.runFrame(fe, t);
end
tracks_replay = ctrl2.tm.allTracks();

same = numel(tracks_live) == numel(tracks_replay) && ...
    all(arrayfun(@(k) isequal(tracks_live(k).hist, tracks_replay(k).hist), 1:numel(tracks_live)));
fprintf('Replay: %d tracks, identical to the live run: %s, cubes left over: %d\n', ...
    numel(tracks_replay), mat2str(same), fe.remaining());
