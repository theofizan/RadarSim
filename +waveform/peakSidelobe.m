function psl = peakSidelobe(tx, ref)
%PEAKSIDELOBE Peak range sidelobe (power, relative to the peak) of the matched filter output.
%
%   Ref: [Levanon04] ch. 2 (docs/references.md)
    r = abs(conv(tx, conj(fliplr(ref)))).^2;
    r = r / max(r);
    [~, m] = max(r);
    lo = m;
    while lo > 1 && r(lo-1) < r(lo)
        lo = lo - 1;
    end
    hi = m;
    while hi < numel(r) && r(hi+1) < r(hi)
        hi = hi + 1;
    end
    r(lo:hi) = 0; % remove the mainlobe down to its first nulls
    psl = max(r);
end
