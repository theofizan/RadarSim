function scn = normalize(scn)
%NORMALIZE Fill in missing scenario fields and default names.
%   A scenario struct has
%     name         short identifier
%     description  one or two sentences
%     targets      struct array from scene.target (may be empty)
%     jammers      struct array from scene.jammer (may be empty)
%     params       partial parameter struct merged over config.defaults
    if ~isfield(scn, 'name'), scn.name = 'custom'; end
    if ~isfield(scn, 'description'), scn.description = ''; end
    if ~isfield(scn, 'params') || isempty(scn.params), scn.params = struct(); end
    if ~isfield(scn, 'targets') || isempty(scn.targets)
        scn.targets = emptyTargets();
    end
    if ~isfield(scn, 'jammers') || isempty(scn.jammers)
        scn.jammers = emptyJammers();
    end
    if iscell(scn.targets)
        scn.targets = [scn.targets{:}];
    end
    if iscell(scn.jammers)
        scn.jammers = [scn.jammers{:}];
    end
    for k = 1:numel(scn.targets)
        if isempty(scn.targets(k).name)
            scn.targets(k).name = sprintf('T%d', k);
        end
    end
    for k = 1:numel(scn.jammers)
        if isempty(scn.jammers(k).name)
            scn.jammers(k).name = sprintf('J%d', k);
        end
    end
end

function t = emptyTargets()
    t = scene.target('pos', [0 0]);
    t = t([]);
end

function j = emptyJammers()
    j = scene.jammer('type', 'SOJ');
    j = j([]);
end
