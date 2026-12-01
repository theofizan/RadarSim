function alpha = cfarAlpha(cfar, step, M, mti)
%CFARALPHA Threshold multiplier for the design Pfa, exponential (square law) noise.
%   alpha = sigproc.cfarAlpha(cfar, step, M, mti)
%     CA: Pfa = (1 + a/N)^-N
%     GO/SO (n cells per half, b = a/n on the half sums X, Y):
%       Pfa_SO = 2 sum_{k=0}^{n-1} C(n-1+k, k) (2+b)^-(n+k),  Pfa_GO = 2(1+b)^-n - Pfa_SO
%     OS (k-th smallest of N): Pfa = prod_{i=0}^{k-1} (N-i)/(N-i+a)
%   GO/SO use an effective n: windowed Doppler bins are correlated, rho_k = DFT of w^2 / sum(w^2),
%   so a row of 2w+1 bins counts as (2w+1)^2 / sum_ij |rho_(i-j)|^2 independent cells.
%
%   Ref: [Finn68], [Hansen80], [Trunk78], [Rohling83], [Gandhi88] (docs/references.md)
    [win, L, w] = sigproc.cfarWindow(cfar, step);
    N = sum(win(:));
    n = sum(sum(win(1:L,:)));
    Me = M - strcmp(mti, '2pulse') - 2*strcmp(mti, '3pulse');
    wd = util.hammingWindow(Me)'.^2;
    rho = abs(fft(wd, M)) / sum(wd);
    nc = 2*w + 1;
    [i1, i2] = meshgrid(0:nc-1);
    n = max(round(n * nc / sum(rho(abs(i1 - i2) + 1).^2, 'all')), 1);
    kk = 0:n-1;
    lc = gammaln(n+kk) - gammaln(kk+1) - gammaln(n);
    so = @(b) 2*sum(exp(lc - (n+kk)*log(2+b)));
    switch cfar.type
        case 'CA'
            alpha = N * (cfar.pfa^(-1/N) - 1);
            return
        case 'SOCA'
            pf = @(a) so(a/n);
        case 'GOCA'
            pf = @(a) 2*(1 + a/n)^(-n) - so(a/n);
        case 'OS'
            k = round(cfar.os_rank*N);
            pf = @(a) exp(sum(log(N-(0:k-1)) - log(N-(0:k-1)+a)));
        otherwise
            error('sigproc:cfar', 'Unknown CFAR type ''%s''.', cfar.type);
    end
    lo = log(1e-3); hi = log(1e6); % bisection in log(alpha), Pfa falls with alpha
    for it = 1:80
        mid = (lo + hi)/2;
        if pf(exp(mid)) > cfar.pfa
            lo = mid;
        else
            hi = mid;
        end
    end
    alpha = exp(hi);
end
