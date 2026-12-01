function n = folds(sea, wf)
%FOLDS Number of range folds (PRI intervals) of sea clutter out to the radar horizon, max 8.
    n = 1;
    if sea.on
        n = min(max(ceil(sea.R_hor / wf.R_amb), 1), 8);
    end
end
