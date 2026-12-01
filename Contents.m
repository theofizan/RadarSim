% RadarSim - modular pulse-Doppler search-and-track radar simulator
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
%   scene      - Scene generator / RF front end: targets, sea clutter, jammers
%   waveform   - Waveform modes, pulse generation, mode manager
%   sigproc    - IQ signal processor: compression, MTI, Doppler, CFAR, monopulse
%   tracker    - Track manager, Kalman filter, home-on-jam angle track
%   scheduler  - Radar resource manager
%   frontend   - Record / replay IQ front ends
%   metrics    - Scoring against truth and model diagnostics
%   viz        - Figures
%   util       - Small helpers
%
% Start with: scenarios.list(), viz.scenario('baseline'), runScenario('baseline')
