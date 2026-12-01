% CONFIG Parameters of the radar and the simulation.
%   defaults  - Every parameter with its default value and units
%   describe  - List parameters as dotted paths
%   build     - Defaults + scenario params + overrides, validated
%   set       - Set parameters by dotted path
%   merge     - Overlay a partial parameter struct (typo checked)
%   derive    - Hardware quantities derived from p.radar (link budget)
%   validate  - Check a parameter set for mistakes
%   preset    - Partial parameter sets for typical radars ('campus_sdr')
%   toText    - Flat key-value file of a parameter set (the C++ radar's configuration)
%   fromText  - Read a key-value file back into a struct
