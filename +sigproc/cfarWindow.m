function [win, L, w] = cfarWindow(cfar, step)
%CFARWINDOW 2D CFAR reference window (range x Doppler mask, 1 = reference cell).
%   Reference range rows are spaced by step bins (so they are ~independent after the matched
%   filter) and take every Doppler column of the window; guard cells and the cell under test
%   are zero. L and w are the window half sizes in range and Doppler.
%
%   Ref: [Richards14] ch. 6 (docs/references.md)
    gr = cfar.guard(1); gd = cfar.guard(2);
    tr = cfar.ref(1); td = cfar.ref(2);
    L = gr + tr*step;
    w = gd + td;
    win = zeros(2*L+1, 2*w+1);
    ref_rows = L + 1 + [-(gr + step*(tr:-1:1)), 0, gr + step*(1:tr)];
    win(ref_rows, :) = 1;
    win(L+1-gr:L+1+gr, td+1:end-td) = 0; % guard cells and CUT
end
