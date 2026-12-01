% SCENARIOS Scenario definitions. Each file returns a scenario struct.
%   list         - Available scenarios and descriptions
%   load         - Scenario by name
%   normalize    - Fill defaults and names in a scenario struct
%   template     - Annotated starting point for a new scenario
%   fromFile     - Read a scenario from JSON (runScenario('file.json') does this)
%   toFile       - Write a scenario to JSON
%   baseline     - Five air targets in receiver noise
%   sea_clutter  - Sea state 3 with a boat in the clutter
%   crossing     - Crossing and overtaking pairs
%   maneuver     - Turning and accelerating targets
%   ssj          - Self screening jammer with home-on-jam
%   soj          - Stand-off jammer with sidelobe canceler and home-on-jam
%   popup        - Late, fast, fluctuating targets over the sea
%   formation    - Closely spaced targets, range and angle resolution
%   raid         - Sixteen aircraft in four groups, adaptive revisits
%   campus       - SDR radar on a rooftop: drones, walkers, a cyclist and a car over ground clutter
