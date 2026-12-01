function s = generate(t, m)
%GENERATE Complex baseband pulse of waveform mode m at times t (s, 0 = pulse start).
%   Unit amplitude inside the pulse, zero outside. Being analytic it can be evaluated at
%   any delay, which is how the scene places echoes at fractional sample delays.
%
%   Ref: [Levanon04] ch. 4 (LFM), ch. 6 (phase codes) (docs/references.md)
    s = zeros(size(t));
    on = t >= 0 & t < m.tau;
    tt = t(on);
    switch m.type
        case 'LFM'
            k = m.B / m.tau; % chirp rate
            s(on) = exp(1j*pi*k*(tt - m.tau/2).^2);
        case 'phase'
            s(on) = exp(1j*waveform.codePhase(tt, m, m.phase_code));
        case 'LFM+phase'
            % each chip is an LFM sub-chirp, chip phases step with a P4 code
            N = m.num_chips;
            tc = m.tau / N;
            tl = mod(tt + 1e-9*tc, tc) - 1e-9*tc; % chip edges belong to the next chip
            s(on) = exp(1j*waveform.codePhase(tt, m, 'P4', N)) .* exp(1j*pi*(m.B/tc)*(tl - tc/2).^2);
        case 'stepped LFM'
            % step i sweeps 0 -> step_mult(i)*f, then jumps back to 0
            steps = m.step_mult;
            f = m.B / max(steps);
            Ts = m.tau / numel(steps);
            n = min(floor(tt / Ts + 1e-9) + 1, numel(steps));
            tl = tt - (n-1)*Ts;
            phase_end = [0 cumsum(pi * steps * f * Ts)]; % keep the phase continuous between steps
            s(on) = exp(1j*(pi*(steps(n)*f/Ts).*tl.^2 + phase_end(n)));
    end
end
