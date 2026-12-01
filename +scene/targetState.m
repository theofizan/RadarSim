function [pos, vel] = targetState(tgt, t)
%TARGETSTATE Position and velocity ([x; y], m and m/s) of a target at times t.
    t = t(:)';
    if isempty(tgt.wp)
        pos = tgt.pos0 + tgt.vel .* t;
        vel = repmat(tgt.vel, 1, numel(t));
        return
    end
    wp = tgt.wp;
    tw = wp(:,1)';
    vseg = diff(wp(:,2:3)) ./ diff(tw)'; % velocity of each leg
    pos = zeros(2, numel(t));
    vel = zeros(2, numel(t));
    for i = 1:numel(t)
        if t(i) <= tw(1)
            pos(:,i) = wp(1,2:3)';             % waiting at the first waypoint
        elseif t(i) >= tw(end)
            vel(:,i) = vseg(end,:)';           % carries on at the final velocity
            pos(:,i) = wp(end,2:3)' + vel(:,i) * (t(i) - tw(end));
        else
            k = find(tw <= t(i), 1, 'last');
            vel(:,i) = vseg(k,:)';
            pos(:,i) = wp(k,2:3)' + vel(:,i) * (t(i) - tw(k));
        end
    end
end
