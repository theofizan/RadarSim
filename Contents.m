% RadarSim - modular pulse-Doppler search-and-track radar simulator
% Version 0.1.0 01-Dec-2026
%
% Run
%   setup            - Add the simulator to the MATLAB path
%   runScenario      - Run a scenario end to end and score it against the truth
%   runTests         - Run the unit and end-to-end tests
%   RadarController  - The radar computer: scheduler, waveforms, processor, tracker
%
% Packages (help <name> for each)
%   config     - Parameters: defaults, overrides, validation, link budget
%   scenarios  - Scenario definitions and the template for new ones
%   scene      - Scene generator / RF front end: targets, clutter, jammers, receiver
%   antenna    - Antenna pattern models (Gaussian, aperture, array, measured) and calibration
%   waveform   - Waveform modes, pulse generation, mode manager
%   sigproc    - IQ signal processor: compression, MTI, Doppler, CFAR, monopulse
%   tracker    - Track manager, Kalman filter, home-on-jam angle track
%   scheduler  - Radar resource manager (search raster, frame or adaptive revisits)
%   frontend   - Record / replay IQ front ends
%   metrics    - Scoring against truth and model diagnostics
%   viz        - Figures
%   util       - Small helpers
%
% Start with: scenarios.list(), viz.scenario('baseline'), runScenario('baseline')
