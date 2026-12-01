function [s, d] = pattern(ant, theta, scan)
%PATTERN One-way sum and difference voltage patterns of the antenna.
%   [s, d] = antenna.pattern(ant, theta, scan)
%     theta  directions (deg, azimuth), any size
%     scan   beam pointing azimuth (deg)
%   s is the sum voltage relative to the beam peak (|s|^2 = one-way power gain), d the
%   difference voltage, scaled so that real(d / s) is the monopulse ratio. A target echo is
%   s^2 in the sum channel and s d in the difference channel (transmit on sum, receive on
%   both); one-way signals such as jamming are s and d.
%
%   Ref: [Sherman11] ch. 4-6, [Skolnik08] ch. 13 (docs/references.md)
    off = theta - scan;
    switch ant.type
        case 'gaussian'
            % Gaussian mainlobe + flat sidelobe floor; amplitude monopulse of slope km inside the
            % mainlobe, difference sidelobes at the sum sidelobe level with a fixed phase
            g = max(exp(-4*log(2)*(off/ant.beamwidth).^2), ant.sidelobe);
            s = sqrt(g);
            main = abs(off) < ant.beamwidth;
            d = s .* exp(2j*pi*mod(7.31*off, 1));
            d(main) = s(main) .* ant.km_nominal .* off(main) / ant.beamwidth;
        case 'aperture'
            % continuous aperture of length L with taper w(x): pattern = FT of the taper
            x = linspace(-0.5, 0.5, 64) * ant.aperture_m;
            w = taper(ant.taper, numel(x));
            [s, d] = arrayFactor(x, w, theta, scan, ant.lambda, 0, false);
        case 'array'
            N = ant.elements;
            x = ((1:N) - (N+1)/2) * ant.spacing * ant.lambda;
            w = taper(ant.taper, N);
            [s, d] = arrayFactor(x, w, theta, scan, ant.lambda, ant.element_exp, ...
                strcmp(ant.scan, 'electronic'));
        case 'table'
            s = interp1(ant.tab_az, ant.tab_sum, off, 'linear', min(ant.tab_sum));
            if isempty(ant.tab_del)
                d = s .* ant.km_nominal .* off / ant.bw_nominal; % amplitude monopulse fallback
            else
                d = interp1(ant.tab_az, ant.tab_del, off, 'linear', 0);
            end
    end
end

function [s, d] = arrayFactor(x, w, theta, scan, lambda, q, electronic)
    % sum over elements at positions x (m) with weights w, phased toward scan
    k = 2*pi/lambda;
    sz = size(theta);
    th = theta(:)';
    if electronic
        u = sind(th) - sind(scan);           % phase steering: pattern in sine space
        elem = max(cosd(th), 0).^q;           % fixed element pattern (array does not rotate)
        norm_elem = max(cosd(scan), 0)^q;
    else
        u = sind(th - scan);                  % the whole array turns to scan
        elem = max(cosd(th - scan), 0).^q;
        norm_elem = 1;
    end
    E = exp(1j * k * x(:) * u);              % elements x directions
    left = x(:) < 0;
    right = x(:) > 0;
    s = (w(:)' * E) / sum(w);
    % phase comparison monopulse: difference of the two halves, rotated to be real near
    % boresight; positive for targets clockwise of the beam (larger azimuth)
    d = -1j * ((w(:)' .* (right' - left')) * E) / sum(w);
    s = reshape(s .* elem / max(norm_elem, eps), sz);
    d = reshape(d .* elem / max(norm_elem, eps), sz);
    if electronic
        s = s * sqrt(max(cosd(scan), 0)); % projected aperture: gain falls as cos(scan)
        d = d * sqrt(max(cosd(scan), 0));
    end
end

function w = taper(type, N)
    n = (0:N-1)' / max(N-1, 1);
    switch type
        case 'uniform'
            w = ones(N, 1);
        case 'hamming'
            w = 0.54 - 0.46*cos(2*pi*n);
        case 'hann'
            w = 0.5 - 0.5*cos(2*pi*n);
            if N > 2, w([1 end]) = w([2 end-1]) / 4; end % keep the end elements alive
        otherwise
            error('antenna:taper', 'Unknown taper ''%s''.', type);
    end
end
