function fig = trackErrors(T, err)
%TRACKERRORS Position error vs time of each confirmed track (from metrics.trackScores).
    fig = figure('Name', 'Track Errors');
    hold on;
    for k = 1:height(T)
        if T.False(k)
            continue
        end
        plot(err{k}(:,1), err{k}(:,2), '.-', 'DisplayName', sprintf('Track %d (%s)', T.Track(k), T.Target{k}));
    end
    grid on;
    xlabel('Time (s)');
    ylabel('Position Error (m)');
    title('Confirmed Track Position Error vs Truth');
    if any(~T.False)
        legend('show', 'Location', 'northeast');
    end
end
