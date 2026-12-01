function setup()
%SETUP Put the simulator on the MATLAB path (run once per session from any folder).
    root = fileparts(mfilename('fullpath'));
    addpath(root);
    fprintf('RadarSim ready (%s)\n', root);
    fprintf('  scenarios.list()           available scenarios\n');
    fprintf('  viz.scenario(''baseline'')   draw a scenario''s geometry\n');
    fprintf('  runScenario(''baseline'')    run one\n');
end
