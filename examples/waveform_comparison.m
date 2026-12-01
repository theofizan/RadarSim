%% Waveform comparison
% The four pulse types at the default settings, then a custom set: an untapered and a
% tapered LFM, a longer P4 code and a three-step stepped LFM.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

viz.waveforms();

hw = config.derive(config.defaults());
modes = {
    waveform.mode('type', 'LFM', 'tau', 20e-6, 'B', 5e6, 'taper', 'none')
    waveform.mode('type', 'LFM', 'tau', 20e-6, 'B', 5e6, 'taper', 'hamming')
    waveform.mode('type', 'phase', 'phase_code', 'P4', 'tau', 40e-6, 'B', 5e6)
    waveform.mode('type', 'stepped LFM', 'tau', 30e-6, 'B', 5e6, 'step_mult', [1 2 3])
};
viz.waveforms(modes, hw);

% the same numbers the simulator uses, as a table
p = config.defaults();
p.waveform.modes = struct('lfm', modes{1}, 'lfm_ham', modes{2}, 'p4_long', modes{3}, 'stepped3', modes{4});
p.waveform.assign = struct('search', 'lfm', 'track', 'lfm_ham', 'hoj', 'lfm');
disp(waveform.WaveformManager(p, hw).summary());
