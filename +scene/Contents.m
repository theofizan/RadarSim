% SCENE Scene generator and RF front end (the only place with the truth).
%   Scene        - Targets + clutter + jammers + antenna + receiver -> IQ cube
%   target       - Define a target (position, motion, RCS, Swerling case)
%   jammer       - Define a spot noise jammer (SSJ or SOJ)
%   targetState  - Target position and velocity at given times
%   antennaGain  - One-way antenna power pattern
%   bandNoise    - Band-limited complex noise
%   receiverImpairments - ADC quantization/clipping, I/Q imbalance, DC, monopulse mismatch
%   gpsTarget    - Truth target from a GPS log, in radar coordinates (field validation)
%   ground.*     - Land clutter: setup, clutter, cnrCompressed (constant gamma + discretes)
%   sea.*        - Sea clutter: setup, sigma0, profile, clutter, folds, cnrCompressed,
%                  profileTable, pathFactor, kPdf
