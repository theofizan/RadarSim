% METRICS Scoring against truth and model diagnostics.
%   scoreDwell    - Search Pd opportunities, hits and false detections
%   trackScores   - Per-track accuracy and false track flag
%   coverage      - Fraction of time each target is held
%   pfaTest       - Measured false alarm rate per CFAR type
%   falseAlarmRate - Empty-scene false alarms of the full processor on recorded dwells
%   pdTest        - Measured Pd vs SNR through the whole chain, with CA-CFAR theory
%   performance   - Design numbers and detection range from the parameters alone
%   clutterStats  - Simulated clutter vs model
%   burnThrough   - Self screening burn-through range
%   printSetup    - Print a run's configuration
