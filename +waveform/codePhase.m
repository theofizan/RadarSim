function phi = codePhase(t, m, code, N)
%CODEPHASE Chip phase (rad) of a phase code at times t inside the pulse.
%   P4: phi_n = pi n^2 / N - pi n, N chips (default N = B tau, same bandwidth as the LFM)
%   Barker13: binary 0/pi
%
%   Ref: [Lewis82] (P4), [Levanon04] ch. 6 (Barker) (docs/references.md)
    switch code
        case 'P4'
            if nargin < 4
                N = max(round(m.B * m.tau), 1);
            end
            n = min(floor(t / (m.tau/N) + 1e-9), N-1); % 1e-9: samples on a chip edge belong to the next chip
            phi = pi*n.^2/N - pi*n;
        case 'Barker13'
            b = [1 1 1 1 1 -1 -1 1 1 -1 1 -1 1];
            n = min(floor(t / (m.tau/13) + 1e-9) + 1, 13);
            phi = pi * (b(n) < 0);
        otherwise
            error('waveform:code', 'Unknown phase code ''%s''.', code);
    end
end
