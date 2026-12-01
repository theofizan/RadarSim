function noise = osNoise(P, win, L, w, rows, alpha, os_rank) %#codegen
%OSNOISE Ordered statistic noise estimate, k = os_rank x N reference cells.
%   Computed exactly only where the cell could pass: if s_j is a reference row's j-th smallest
%   Doppler value, fewer than nr*(j-1) + ncut values lie below min over rows of s_j, so that
%   min is a lower bound on x_(k). Cells that fail against the bound cannot pass the exact test.
%
%   Ref: [Rohling83] (docs/references.md)
    [Nr, M] = size(P);
    N = sum(win(:));
    k = round(os_rank*N);
    ref_rows = find(all(win, 2)) - (L+1);
    nr = numel(ref_rows);
    ncut = sum(win(L+1,:));
    j = min(floor((k - 1 - ncut)/nr) + 1, 2*w+1);
    noise = zeros(Nr, M);
    if j >= 1
        S = zeros(Nr, M, 2*w+1);
        for c = -w:w
            S(:,:,c+w+1) = circshift(P, -c, 2);
        end
        S = sort(S, 3);
        Sj = S(:,:,j);
        lb = Inf(numel(rows), M);
        for i = 1:numel(ref_rows)
            lb = min(lb, Sj(rows + ref_rows(i), :));
        end
        noise(rows,:) = lb;
    end
    cand = false(Nr, M);
    cand(rows,:) = P(rows,:) > alpha * noise(rows,:);
    [ci, cj] = find(cand);
    [dr, dd] = find(win);
    idx = (ci + dr' - (L+1)) + Nr*mod(cj + dd' - (w+1) - 1, M);
    vals = sort(reshape(P(idx), size(idx)), 2);
    noise(sub2ind([Nr M], ci, cj)) = vals(:, k);
end
