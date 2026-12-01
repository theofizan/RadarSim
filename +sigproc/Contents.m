% SIGPROC IQ signal processor (no access to truth).
%   SignalProcessor   - IQ dwell -> detections, noise rise, jam strobe
%   rangeDoppler      - Pulse compression, MTI, Doppler FFT
%   pulseCompress     - Fast-convolution matched filter
%   mtiFilter         - 2- and 3-pulse cancellers
%   cfar2d            - 2D CA / GOCA / SOCA / OS CFAR
%   cfarAlpha         - Threshold multiplier for a design Pfa
%   cfarWindow        - CFAR reference window
%   osNoise           - Ordered statistic noise estimate
%   blankSidelobes    - Remove range / Doppler sidelobe detections
%   sidelobeCanceller - Auxiliary channel jamming canceller
%   mergeBeams        - Merge detections of one target across beams
%   emptyDetections   - Detection struct format
%   processDwell      - Numeric core for one dwell (MATLAB Coder ready, see tools/build_mex.m)
