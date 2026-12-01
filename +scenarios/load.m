function scn = load(name)
%LOAD Scenario struct by name, e.g. scenarios.load('baseline') runs +scenarios/baseline.m.
    name = char(name);
    if isempty(which(['scenarios.' name]))
        avail = scenarios.list();
        error('scenarios:unknown', 'No scenario ''%s''. Available: %s.', name, strjoin(avail.Name, ', '));
    end
    scn = feval(['scenarios.' name]);
    if ~isfield(scn, 'name') || isempty(scn.name)
        scn.name = name;
    end
end
