% WAVEFORM Waveform modes and the mode manager.
%   WaveformManager - Designed modes, mode per dwell type, frequency agility
%   mode            - Define a waveform mode
%   design          - Matched filter, axes and sidelobe levels for a mode
%   generate        - Analytic complex baseband pulse
%   codePhase       - P4 and Barker 13 chip phases
%   checkMode       - Validate a mode against the sample rate
%   peakSidelobe    - Matched filter peak sidelobe level
%   spectrogram     - Short-time Fourier transform
%   export          - Write transmit samples for an SDR / AWG (int16, float32, mat)
