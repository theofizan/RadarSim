function checkMode(m, fs, name)
%CHECKMODE Validate a waveform mode against the ADC sample rate.
    types = {'LFM', 'phase', 'LFM+phase', 'stepped LFM'};
    if ~any(strcmp(m.type, types))
        error('config:invalid', '%s.type must be one of: %s.', name, strjoin(types, ', '));
    end
    if ~any(strcmp(m.taper, {'auto', 'hamming', 'none'}))
        error('config:invalid', '%s.taper must be ''auto'', ''hamming'' or ''none''.', name);
    end
    if strcmp(m.type, 'phase') && ~any(strcmp(m.phase_code, {'P4', 'Barker13'}))
        error('config:invalid', '%s.phase_code must be ''P4'' or ''Barker13''.', name);
    end
    span = m.B;
    if strcmp(m.type, 'stepped LFM')
        span = 2*m.B; % sweeps 0 -> B rather than -B/2 -> B/2
    end
    if span > fs
        error('config:invalid', '%s: bandwidth %.1f MHz does not fit the %.1f MHz sample rate.', ...
            name, span/1e6, fs/1e6);
    end
    if isempty(m.PRF) || any(m.PRF <= 0)
        error('config:invalid', '%s.PRF must be one or more positive values (Hz).', name);
    end
    if any(m.tau * m.PRF >= 0.5)
        error('config:invalid', '%s: duty cycle %.0f%% is too high (pulse %.1f us, PRI %.1f us).', ...
            name, 100*m.tau*max(m.PRF), m.tau*1e6, 1e6/max(m.PRF));
    end
    if ~isempty(m.rx_window) && (m.rx_window <= m.tau || any(m.rx_window > 1 ./ m.PRF))
        error('config:invalid', '%s.rx_window must be longer than the pulse and at most one PRI.', name);
    end
    if round(m.tau * fs) < 2
        error('config:invalid', '%s: pulse is shorter than two samples.', name);
    end
end
