function y = mtiFilter(y, type) %#codegen
%MTIFILTER Clutter rejection across slow time (rows), before the Doppler FFT.
%   'none'    unchanged
%   '2pulse'  canceler [1 -1], one pulse fewer
%   '3pulse'  canceler [1 -2 1], two pulses fewer
%   'mean'    zero-Doppler canceler: subtract each range bin's slow-time mean. Removes stable
%             transmit leakage and stationary clutter exactly and notches only zero Doppler
%             (the cheap fix for full-duplex radios); keeps all pulses
%
%   Ref: [Richards14] ch. 5, [Skolnik08] ch. 2 (docs/references.md)
    switch type
        case 'none'
        case '2pulse'
            y = y(2:end,:) - y(1:end-1,:);
        case '3pulse'
            y = y(3:end,:) - 2*y(2:end-1,:) + y(1:end-2,:);
        case 'mean'
            y = y - mean(y, 1);
        otherwise
            error('sigproc:mti', 'Unknown MTI type ''%s''.', type);
    end
end
