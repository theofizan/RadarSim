function [ri, di, delta, ratio, snr, P, med, strobe] = processDwell(S, D, prm) %#codegen
%PROCESSDWELL The numeric core of the signal processor for one dwell (code generation ready).
%   [ri, di, delta, ratio, snr, P, med, strobe] = sigproc.processDwell(S, D, prm)
%     S, D    sum and difference channels, pulses x range samples (after any SLC)
%     prm     plain struct of numbers and text (no handles), built by SignalProcessor:
%             H, Nfft, M (matched filter, FFT size, Doppler bins), mti, cfar (type, guard,
%             ref, os_rank), alpha, step, num_tx, blind (range bins blanked while transmitting),
%             notch (1 x M logical), psl, psl_dop, margin
%   Outputs, one element per detection (column vectors):
%     ri, di   range / Doppler bin
%     delta    parabolic range interpolation offset (bins)
%     ratio    monopulse ratio real(delta / sum)
%     snr      cell power over the CFAR noise estimate
%   and P (range x Doppler power), med (its median, for the noise floor rise) and strobe
%   (power-weighted monopulse ratio over the whole map, for the jam strobe bearing).
%
%   This function and everything it calls use only constructs MATLAB Coder supports, so
%   tools/build_mex.m compiles it to portable C (build_mex('lib')) for an embedded target, or
%   to a MEX that is checked against this code; SignalProcessor runs the MEX instead when
%   p.proc.use_mex is true and it has been built.
%
%   Ref: [Richards14] ch. 4-6, [Sherman11] (docs/references.md)
    Xs = sigproc.rangeDoppler(S, prm, prm.mti);
    Xd = sigproc.rangeDoppler(D, prm, prm.mti);
    P = abs(Xs).^2;
    med = median(P(:));
    strobe = real(sum(Xd(:) .* conj(Xs(:))) / sum(P(:)));

    [ri, di, noise] = sigproc.cfar2d(P, prm.cfar, prm.alpha, prm.step, prm.blind, prm.notch);
    [ri, di] = sigproc.blankSidelobes(ri, di, P, prm.psl, prm.psl_dop, prm.num_tx, prm.margin);

    n = numel(ri);
    delta = zeros(n, 1);
    ratio = zeros(n, 1);
    snr = zeros(n, 1);
    for k = 1:n
        r = ri(k);
        d = di(k);
        y1 = P(r-1,d); y2 = P(r,d); y3 = P(r+1,d);
        den = y1 - 2*y2 + y3;
        if den ~= 0
            delta(k) = max(min(0.5*(y1 - y3) / den, 0.5), -0.5); % parabolic range interpolation
        end
        ratio(k) = real(Xd(r,d) / Xs(r,d)); % monopulse
        snr(k) = P(r,d) / noise(r,d);
    end
end
