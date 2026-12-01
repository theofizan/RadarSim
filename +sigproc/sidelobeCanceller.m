function [x, w] = sidelobeCanceller(x, aux)
%SIDELOBECANCELLER Single auxiliary channel sidelobe canceller.
%   [y, w] = sigproc.sidelobeCanceller(x, aux) subtracts w * aux from x with the Wiener weight
%   w = E[x a*] / E[|a|^2], estimated over the whole dwell. The auxiliary (omni, gain above the
%   main sidelobes and far below the mainlobe) sees a sidelobe jammer at about the level the
%   main channel does, but hardly any target. Cancelling also adds |w|^2 x aux noise, so with
%   the jammer in the mainlobe (w large) it can make things worse: the output is kept only if
%   it has less power than the input. A mainlobe target is cancelled along with a mainlobe
%   jammer, since its aux echo times w matches its main echo.
%
%   Ref: [Applebaum76], [Skolnik08] ch. 24 (docs/references.md)
    pa = sum(abs(aux(:)).^2);
    w = 0;
    if pa == 0
        return
    end
    wt = sum(x(:) .* conj(aux(:))) / pa;
    y = x - wt * aux;
    if sum(abs(y(:)).^2) < sum(abs(x(:)).^2)
        x = y;
        w = wt;
    end
end
