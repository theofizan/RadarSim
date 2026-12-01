function toFile(scn, file)
%TOFILE Write a scenario to a JSON file that scenarios.fromFile reads back.
%   scenarios.toFile(scenarios.crossing(), 'crossing.json')
%   scenarios.toFile('maneuver', 'maneuver.json')
%   Targets are written as their initial position and velocity, or their waypoints;
%   parameter overrides are written as given.
    if ischar(scn) || isstring(scn)
        scn = scenarios.load(scn);
    end
    scn = scenarios.normalize(scn);
    out.name = scn.name;
    out.description = scn.description;
    out.targets = cell(1, numel(scn.targets));
    for k = 1:numel(scn.targets)
        t = scn.targets(k);
        e = struct('name', t.name);
        if isempty(t.wp)
            e.pos = t.pos0';
            e.vel = t.vel';
        else
            e.waypoints = t.wp;
        end
        e.rcs = t.rcs;
        e.swerling = t.swerling;
        e.alt = t.alt;
        if t.t_on > 0, e.t_on = t.t_on; end
        if isfinite(t.t_off), e.t_off = t.t_off; end
        out.targets{k} = e;
    end
    out.jammers = cell(1, numel(scn.jammers));
    for k = 1:numel(scn.jammers)
        j = scn.jammers(k);
        e = struct('name', j.name, 'type', j.type);
        if strcmp(j.type, 'SSJ')
            e.host = j.host;
        else
            e.pos = j.pos0';
            e.vel = j.vel';
        end
        if isempty(j.jnr_dB)
            e.erp = j.erp;
        else
            e.jnr_dB = j.jnr_dB;
        end
        e.Bj = j.Bj;
        e.fj = j.fj;
        out.jammers{k} = e;
    end
    out.params = scn.params;
    fid = fopen(file, 'w');
    if fid < 0
        error('scenarios:json', 'Cannot write %s.', file);
    end
    fwrite(fid, jsonencode(out, 'PrettyPrint', true));
    fclose(fid);
end
