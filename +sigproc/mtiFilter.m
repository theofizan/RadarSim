function y = mtiFilter(y, type) %#codegen
%MTIFILTER Pulse canceller across slow time (rows): 'none', '2pulse' [1 -1] or '3pulse' [1 -2 1].
%   Output has 1 or 2 fewer pulses.
%
%   Ref: [Richards14] ch. 5, [Skolnik08] ch. 2 (docs/references.md)
    switch type
        case 'none'
        case '2pulse'
            y = y(2:end,:) - y(1:end-1,:);
        case '3pulse'
            y = y(3:end,:) - 2*y(2:end-1,:) + y(1:end-2,:);
        otherwise
            error('sigproc:mti', 'Unknown MTI type ''%s''.', type);
    end
end
