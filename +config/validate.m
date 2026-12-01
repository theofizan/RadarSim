function validate(p, scn)
%VALIDATE Check a resolved parameter set (and optional scenario) for mistakes.
%   Throws an error naming the offending parameter.
    mustBeOneOf(p.radar.pol, {'HH', 'VV'}, 'radar.pol');
    mustBeOneOf(p.proc.mti, {'none', '2pulse', '3pulse', 'mean'}, 'proc.mti');
    mustBeOneOf(p.proc.cfar.type, {'CA', 'GOCA', 'SOCA', 'OS'}, 'proc.cfar.type');
    mustBeOneOf(p.env.sigma0_model, {'NRL', 'GIT'}, 'env.sigma0_model');
    mustBeOneOf(p.sched.revisit, {'frame', 'adaptive', 'none'}, 'sched.revisit');
    mustBeOneOf(p.track.filter, {'cv', 'imm'}, 'track.filter');
    mustBeOneOf(p.sim.display, {'ppi', 'console'}, 'sim.display');
    mustBeOneOf(p.radar.antenna.type, {'gaussian', 'aperture', 'array', 'table'}, 'radar.antenna.type');
    mustBeOneOf(p.radar.antenna.taper, {'uniform', 'hamming', 'hann'}, 'radar.antenna.taper');
    mustBeOneOf(p.radar.antenna.scan, {'electronic', 'mechanical'}, 'radar.antenna.scan');
    if ~isempty(p.env.sea_state) && ~(isscalar(p.env.sea_state) && any(p.env.sea_state == 0:6))
        error('config:invalid', 'env.sea_state must be an integer 0-6 or [] (no clutter).');
    end
    if p.radar.beamwidth <= 0
        error('config:invalid', 'radar.beamwidth must be positive.');
    end
    if ~isscalar(p.sched.dwell_slot) || ~(p.sched.dwell_slot >= 0)
        error('config:invalid', 'sched.dwell_slot must be a time >= 0 (s).');
    end
    if numel(p.sched.search_sector) ~= 2 || diff(p.sched.search_sector) < 0
        error('config:invalid', 'sched.search_sector must be [az_min az_max] in degrees.');
    end
    if ~isempty(p.radar.adc_bits) && ~(isscalar(p.radar.adc_bits) && p.radar.adc_bits >= 1 && ...
            p.radar.adc_bits == round(p.radar.adc_bits))
        error('config:invalid', 'radar.adc_bits must be a positive integer or [] (ideal).');
    end
    if p.eccm.agile_channels < 1
        error('config:invalid', 'eccm.agile_channels must be >= 1.');
    end

    modes = fieldnames(p.waveform.modes);
    for k = 1:numel(modes)
        waveform.checkMode(p.waveform.modes.(modes{k}), p.radar.fs, ['waveform.modes.' modes{k}]);
        m = p.waveform.modes.(modes{k});
        min_pulses = 3 + strcmp(p.proc.mti, '2pulse') + 2*strcmp(p.proc.mti, '3pulse');
        if m.pulses < min_pulses
            error('config:invalid', 'waveform.modes.%s.pulses must be at least %d with MTI ''%s''.', ...
                modes{k}, min_pulses, p.proc.mti);
        end
    end
    for t = fieldnames(p.waveform.assign)'
        if ~isfield(p.waveform.modes, p.waveform.assign.(t{1}))
            error('config:invalid', 'waveform.assign.%s = ''%s'' is not a defined mode (%s).', ...
                t{1}, p.waveform.assign.(t{1}), strjoin(modes, ', '));
        end
    end

    if nargin > 1
        for k = 1:numel(scn.jammers)
            j = scn.jammers(k);
            if strcmp(j.type, 'SSJ') && ~any(strcmp(j.host, {scn.targets.name}))
                error('config:invalid', 'Jammer %d rides on target ''%s'', which is not in the scenario.', ...
                    k, j.host);
            end
        end
        names = {scn.targets.name};
        if numel(unique(names)) < numel(names)
            error('config:invalid', 'Target names must be unique.');
        end
    end
end

function mustBeOneOf(v, opts, name)
    if ~(ischar(v) || isstring(v)) || ~any(strcmp(v, opts))
        error('config:invalid', '%s must be one of: %s.', name, strjoin(opts, ', '));
    end
end
