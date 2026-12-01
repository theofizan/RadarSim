function build_mex(target)
%BUILD_MEX Compile the signal processor core (sigproc.processDwell) with MATLAB Coder.
%   build_mex          MEX file processDwell_mex in the repository root; SignalProcessor uses
%                      it automatically (p.proc.use_mex). Checks it against the MATLAB code on
%                      a real dwell and times both.
%   build_mex('lib')   standalone C source and a static library in codegen/lib/processDwell:
%                      the starting point for running the processing chain on embedded hardware
%   Needs MATLAB Coder and a C compiler (mex -setup C). Input sizes are variable, so one build
%   serves every waveform mode; text parameters (MTI and CFAR type) are runtime inputs.
%   The build runs in a temporary folder because compiler scripts break on paths with spaces.
    if nargin < 1
        target = 'mex';
    end
    root = fileparts(fileparts(mfilename('fullpath')));
    addpath(root);
    old = cd(root);
    restore = onCleanup(@() cd(old));

    % example inputs from the default radar, then make every array size variable
    p = config.defaults();
    hw = config.derive(p);
    wfm = waveform.WaveformManager(p, hw);
    wf = wfm.get('search');
    proc = sigproc.SignalProcessor(config.set(p, 'proc.use_mex', false), hw);
    prm = proc.params(wf);
    S_t = coder.typeof(complex(0), [Inf Inf], [1 1]);
    prm_t = coder.typeof(prm);
    prm_t.Fields.H = coder.typeof(complex(0), [1 Inf], [0 1]);
    prm_t.Fields.notch = coder.typeof(false, [1 Inf], [0 1]);
    prm_t.Fields.mti = coder.typeof('none', [1 Inf], [0 1]);
    prm_t.Fields.cfar.Fields.type = coder.typeof('CA', [1 Inf], [0 1]);
    prm_t.Fields.blind = coder.typeof(0);

    % the generated build scripts call each other by relative name; some shells set
    % NoDefaultCurrentDirectoryInExePath, which stops cmd.exe finding them
    if ispc && ~isempty(getenv('NoDefaultCurrentDirectoryInExePath'))
        setenv('NoDefaultCurrentDirectoryInExePath', '');
    end
    bld = fullfile(tempdir, 'radarsim_codegen');
    if ~exist(bld, 'dir')
        mkdir(bld);
    end
    cd(bld);
    switch target
        case 'mex'
            cfg = coder.config('mex');
            cfg.IntegrityChecks = false;       % no run-time bounds checks: speed
            cfg.ResponsivenessChecks = false;
            cfg.EnableOpenMP = true;
            codegen('-config', cfg, 'sigproc.processDwell', '-args', {S_t, S_t, prm_t}, ...
                '-o', 'processDwell_mex', '-d', fullfile(bld, 'mex'));
            copyfile(fullfile(bld, ['processDwell_mex.' mexext]), root);
            cd(root);
            rehash;
            fprintf('Built %s\n', fullfile(root, ['processDwell_mex.' mexext]));
            check(wf, hw);
        case 'lib'
            cfg = coder.config('lib');
            cfg.GenerateReport = true;
            codegen('-config', cfg, 'sigproc.processDwell', '-args', {S_t, S_t, prm_t}, ...
                '-d', fullfile(bld, 'lib'));
            out = fullfile(root, 'codegen', 'lib', 'processDwell');
            if ~exist(out, 'dir')
                mkdir(out);
            end
            copyfile(fullfile(bld, 'lib'), out);
            fprintf('C library and sources in %s\n', out);
        otherwise
            error('build_mex:target', 'target must be ''mex'' or ''lib''.');
    end
end

function check(wf, hw)
    % one dwell with targets and clutter through MATLAB and MEX: same answer, and timing
    [p, scn] = config.build('sea_clutter');
    world = scene.Scene(p, scn, hw);
    dw = struct('id', 1, 'type', 'search', 'az', 15, 't0', 0, 'mode', 'search', 'freq_offset', 0, ...
        'track_id', NaN, 'duration', wf.duration);
    cube = world.transmitReceive(dw, wf);
    for type = {'CA', 'OS'}
        pp = config.set(p, 'proc.cfar.type', type{1}, 'proc.use_mex', false);
        pr = sigproc.SignalProcessor(pp, hw);
        prm = pr.params(wf);
        a = cell(1, 8);
        b = cell(1, 8);
        [a{:}] = sigproc.processDwell(cube.sum, cube.del, prm);
        [b{:}] = processDwell_mex(cube.sum, cube.del, prm);
        same = isequal(a{1}, b{1}) && isequal(a{2}, b{2}) && ...
            max(abs(a{6}(:) - b{6}(:))) <= 1e-9 * max(a{6}(:));
        n = 20;
        tic;
        for i = 1:n
            sigproc.processDwell(cube.sum, cube.del, prm);
        end
        tm = toc / n;
        tic;
        for i = 1:n
            processDwell_mex(cube.sum, cube.del, prm);
        end
        tx = toc / n;
        fprintf('%-3s CFAR: %d detections, MEX matches MATLAB: %s, %.1f ms -> %.1f ms per dwell (x%.1f)\n', ...
            type{1}, numel(a{1}), mat2str(same), 1e3*tm, 1e3*tx, tm/tx);
    end
end
