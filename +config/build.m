function [p, scn] = build(scn, varargin)
%BUILD Resolve a scenario into a full parameter set.
%   [p, scn] = config.build('baseline')            scenario by name (+scenarios/baseline.m)
%   [p, scn] = config.build(scn)                   scenario struct
%   [p, scn] = config.build(scn, 'path', value...) extra overrides, e.g. 'env.sea_state', 4
%
%   Order of precedence: config.defaults < scenario params < name-value overrides.
    if ischar(scn) || isstring(scn)
        scn = scenarios.load(scn);
    end
    scn = scenarios.normalize(scn);
    p = config.defaults();
    p = config.merge(p, scn.params);
    p = config.set(p, varargin{:});
    if p.eccm.slc
        p.radar.aux_channel = true; % the canceller needs the auxiliary receiver
    end
    config.validate(p, scn);
end
