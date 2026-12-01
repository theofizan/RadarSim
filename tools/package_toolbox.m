function file = package_toolbox(version)
%PACKAGE_TOOLBOX Build RadarSim.mltbx, a one-click installable MATLAB toolbox.
%   package_toolbox            version from Contents.m
%   package_toolbox('0.2.0')
%   The toolbox holds the code, examples and docs (not tests, legacy, results or build
%   output) and adds itself to the path on install. Attach the .mltbx to a GitHub release.
%   Needs R2023a or newer (matlab.addons.toolbox.ToolboxOptions).
    root = fileparts(fileparts(mfilename('fullpath')));
    if nargin < 1
        tok = regexp(fileread(fullfile(root, 'Contents.m')), 'Version\s+([\d\.]+)', 'tokens', 'once');
        version = tok{1};
    end
    % a fixed identifier, so installing a newer version replaces the old one
    opts = matlab.addons.toolbox.ToolboxOptions(root, '6f0d9c2e-5b1a-4c6e-9a43-2d8e1f7b9c10');
    opts.ToolboxName = 'RadarSim';
    opts.ToolboxVersion = version;
    opts.Summary = 'Modular pulse-Doppler search-and-track radar simulator.';
    opts.Description = ['Scene generator (targets, K-distributed sea clutter, jammers, receiver ' ...
        'impairments) and a radar controller (scheduler, waveform modes, IQ signal processor, ' ...
        'CV/IMM track manager) that only sees IQ, with scenarios, validation and a hardware path.'];
    opts.AuthorName = 'Nicolas Sayed';
    opts.MinimumMatlabRelease = 'R2022a';
    keep = ~contains(opts.ToolboxFiles, [filesep 'legacy' filesep]) & ...
        ~contains(opts.ToolboxFiles, [filesep 'tests' filesep]) & ...
        ~contains(opts.ToolboxFiles, [filesep 'results' filesep]) & ...
        ~contains(opts.ToolboxFiles, [filesep 'codegen' filesep]) & ...
        ~contains(opts.ToolboxFiles, [filesep '.git']) & ...
        ~endsWith(opts.ToolboxFiles, {'.mltbx', ['.' mexext]});
    opts.ToolboxFiles = opts.ToolboxFiles(keep);
    opts.ToolboxMatlabPath = {root};
    file = fullfile(root, sprintf('RadarSim-%s.mltbx', version));
    opts.OutputFile = file;
    matlab.addons.toolbox.packageToolbox(opts);
    fprintf('Packaged %d files into %s\n', numel(opts.ToolboxFiles), file);
end
