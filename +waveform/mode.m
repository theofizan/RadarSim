function m = mode(varargin)
%MODE Define a waveform mode (one dwell's transmission).
%   m = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, 'PRF', 4e3, 'pulses', 64)
%
%   Fields (defaults in brackets)
%     type        'LFM', 'phase', 'LFM+phase' or 'stepped LFM'          ['LFM']
%     tau         pulse length (s)                                     [20e-6]
%     B           swept / coded bandwidth (Hz)                         [5e6]
%     PRF         pulse repetition frequency (Hz); several values make a  [5e3]
%                 staggered mode: successive dwells cycle through them, which moves MTI
%                 blind speeds and Doppler ambiguities from dwell to dwell
%     pulses      pulses per dwell (Doppler FFT length)                [32]
%     phase_code  'P4' or 'Barker13', for type 'phase'                 ['P4']
%     num_chips   LFM sub-chirps, for type 'LFM+phase'                 [16]
%     step_mult   sweep multiples, for type 'stepped LFM'              [[1 2]]
%     taper       receive taper: 'auto' (Hamming for LFM only), 'hamming' or 'none'  ['auto']
%     rx_window   receive range gate (s): only this much of each PRI is recorded, e.g.
%                 2*1600/c for 1.6 km; [] records the whole PRI                     [[]]
    m = struct('type', 'LFM', 'tau', 20e-6, 'B', 5e6, 'PRF', 5e3, 'pulses', 32, ...
        'phase_code', 'P4', 'num_chips', 16, 'step_mult', [1 2], 'taper', 'auto', 'rx_window', []);
    if mod(numel(varargin), 2) ~= 0
        error('waveform:mode', 'Arguments must be name, value pairs.');
    end
    for i = 1:2:numel(varargin)
        name = varargin{i};
        if ~isfield(m, name)
            error('waveform:mode', 'Unknown waveform mode field ''%s''. Valid: %s.', name, ...
                strjoin(fieldnames(m), ', '));
        end
        m.(name) = varargin{i+1};
    end
end
