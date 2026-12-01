function [ri, di, noise, cross] = cfar2d(P, cfar, alpha, step, blind, notch) %#codegen
%CFAR2D Two-dimensional CFAR detector on a range x Doppler power map.
%   [ri, di, noise, cross] = sigproc.cfar2d(P, cfar, alpha, step, blind, notch)
%     P          range x Doppler power
%     cfar       p.proc.cfar (type 'CA', 'GOCA', 'SOCA' or 'OS', guard, ref, os_rank)
%     alpha      threshold multiplier (sigproc.cfarAlpha)
%     step       range spacing of reference rows (wf.cfar_step)
%     blind      range bins blanked while transmitting (wf.num_tx); cells whose window would
%                reach into them or past the far edge are not tested
%     notch      1 x Doppler logical, columns where detection is suppressed (clutter notch)
%   ri, di are the range/Doppler indices of local peaks that cross the threshold; noise is
%   the noise estimate per cell (Inf where nothing is tested), cross the raw threshold mask.
%   Circular in Doppler. GO/SO compare the leading and lagging range halves of the window.
%
%   Ref: [Finn68], [Hansen80], [Trunk78], [Rohling83], [Richards14] ch. 6 (docs/references.md)
    [win, L, w] = sigproc.cfarWindow(cfar, step);
    [Nr, M] = size(P);
    rows = blind+L+1 : Nr-L;
    Pp = [P(:, end-w+1:end), P, P(:, 1:w)];
    noise = zeros(size(Pp)); %#ok<PREALL> (defined on every path, for code generation)
    switch cfar.type
        case 'CA'
            noise = conv2(Pp, win, 'same') / sum(win(:));
        case {'GOCA', 'SOCA'}
            lead = win; lead(L+1:end, :) = 0;
            lag = win; lag(1:L+1, :) = 0;
            n1 = conv2(Pp, lead, 'same') / sum(lead(:));
            n2 = conv2(Pp, lag, 'same') / sum(lag(:));
            if strcmp(cfar.type, 'GOCA')
                noise = max(n1, n2);
            else
                noise = min(n1, n2);
            end
        case 'OS'
            noise = sigproc.osNoise(P, win, L, w, rows, alpha, cfar.os_rank);
            noise = [zeros(Nr, w), noise, zeros(Nr, w)];
    end
    noise = noise(:, w+1:end-w);
    valid = false(Nr, 1);
    valid(rows) = true;
    noise(~valid, :) = Inf;
    if nargin >= 6 && any(notch)
        noise(:, notch) = Inf;
    end

    cross = P > alpha * noise;
    [ri, di] = find(cross);

    % keep only local peaks (3 x 3, circular in Doppler)
    keep = true(size(ri));
    for k = 1:numel(ri)
        rr = ri(k)-1:ri(k)+1;
        dd = mod(di(k)-2:di(k), M) + 1;
        nb = P(rr, dd);
        keep(k) = P(ri(k), di(k)) >= max(nb(:));
    end
    ri = ri(keep);
    di = di(keep);
end
