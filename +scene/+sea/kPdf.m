function p = kPdf(z, nu)
%KPDF K-distributed amplitude pdf with unit mean power and shape nu.
%   p(z) = 4 nu^((nu+1)/2) z^nu K_{nu-1}(2 sqrt(nu) z) / Gamma(nu)
%
%   Ref: [Ward13] ch. 3 (docs/references.md)
    x = 2*sqrt(nu)*z;
    p = exp(log(4) + (nu+1)/2*log(nu) + nu*log(z) - gammaln(nu) + log(besselk(nu-1, x, 1)) - x);
    p(z == 0) = 0;
end
