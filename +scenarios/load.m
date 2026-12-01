function scn = load(name)
%LOAD Scenario struct by name, e.g. scenarios.load('baseline') runs +scenarios/baseline.m.
%   A name ending in .json is read with scenarios.fromFile.
    name = char(name);
    if endsWith(lower(name), '.json')
        scn = scenarios.fromFile(name);
        return
    end
    if isempty(which(['scenarios.' name]))
        avail = scenarios.list();
        error('scenarios:unknown', 'No scenario ''%s''. Available: %s.', name, strjoin(avail.Name, ', '));
    end
    scn = feval(['scenarios.' name]);
    if ~isfield(scn, 'name') || isempty(scn.name)
        scn.name = name;
    end
end
