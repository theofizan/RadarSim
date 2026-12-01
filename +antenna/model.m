function ant = model(r, lambda)
%MODEL Antenna description from the radar parameters, with its derived beam figures.
%   ant = antenna.model(p.radar, lambda)
%   p.radar.antenna.type selects the pattern model:
%     'gaussian'  Gaussian mainlobe of radar.beamwidth (deg) with a flat sidelobe floor at
%                 radar.sidelobe_dB and amplitude monopulse of slope radar.km (the classic
%                 textbook idealization, and the simulator's validated default)
%     'aperture'  continuous linear aperture of length L = aperture_m with a receive taper
%                 ('uniform', 'hamming', 'hann'): sinc-like pattern with real sidelobes
%     'array'     N-element uniform linear array (elements, spacing in wavelengths, taper,
%                 element pattern cos^element_exp); scan = 'electronic' steers by phase (the
%                 beam broadens as 1/cos(scan) and loses gain), 'mechanical' turns the whole
%                 array. Sum = all elements, difference = left half minus right half (phase
%                 comparison monopulse, as with two receive channels)
%     'table'     measured one-way pattern from table_file: columns az (deg), sum gain (dB) and
%                 optionally difference gain (dB, signed by angle); mechanically scanned
%   Derived fields: beamwidth (3 dB, deg) and km (monopulse slope, per beamwidth) at
%   boresight, peak sidelobe (dB), and cal (scan az, beamwidth, km), the calibration table
%   the signal processor uses to turn the monopulse ratio into an angle.
%
%   Ref: [Sherman11], [Skolnik08] ch. 13 (docs/references.md)
    a = r.antenna;
    ant = a;
    ant.lambda = lambda;
    ant.sidelobe = util.undb(r.sidelobe_dB);
    ant.bw_nominal = r.beamwidth;
    ant.km_nominal = r.km;
    switch a.type
        case 'gaussian'
            ant.beamwidth = r.beamwidth;
            ant.km = r.km;
        case 'table'
            T = readmatrix(a.table_file);
            ant.tab_az = T(:,1);
            ant.tab_sum = 10.^(T(:,2)/20) / max(10.^(T(:,2)/20));
            if size(T, 2) >= 3
                ant.tab_del = sign(T(:,1)) .* 10.^(T(:,3)/20) / max(10.^(T(:,2)/20));
            else
                ant.tab_del = [];
            end
        case 'aperture'
            if isempty(a.aperture_m)
                k = struct('uniform', 0.886, 'hamming', 1.30, 'hann', 1.44); % beamwidth factors
                ant.aperture_m = k.(a.taper) * lambda / (r.beamwidth * pi/180);
            end
        case 'array'
        otherwise
            error('antenna:type', 'Unknown antenna type ''%s''.', a.type);
    end
    if ~strcmp(a.type, 'gaussian')
        [ant.beamwidth, ant.km, ant.psl_dB] = measure(ant, 0);
    else
        ant.psl_dB = r.sidelobe_dB;
    end
    % calibration table over scan angle (flat unless the beam changes with scan)
    scans = (-60:5:60)';
    ant.cal = [scans, repmat(ant.beamwidth, numel(scans), 1), repmat(ant.km, numel(scans), 1)];
    if strcmp(a.type, 'array') && strcmp(a.scan, 'electronic')
        for i = 1:numel(scans)
            [ant.cal(i,2), ant.cal(i,3)] = measure(ant, scans(i));
        end
    end
end

function [bw, km, psl] = measure(ant, scan)
    % 3 dB beamwidth, monopulse slope and peak sidelobe of the pattern steered to scan
    th = scan + (-30:0.01:30);
    [s, d] = antenna.pattern(ant, th, scan);
    P = abs(s).^2;
    [~, i0] = max(P);
    lo = find(P(1:i0) < P(i0)/2, 1, 'last'); % relative to this beam's peak (scan loss)
    hi = i0 - 1 + find(P(i0:end) < P(i0)/2, 1, 'first');
    bw = th(hi) - th(lo);
    % slope of the monopulse ratio within +/- bw/4, per beamwidth
    near = abs(th - scan) < bw/4;
    c = polyfit((th(near) - scan) / bw, real(d(near) ./ s(near)), 1);
    km = c(1);
    % peak sidelobe: largest local maximum outside the mainlobe nulls
    n1 = find(diff(P(1:i0)) < 0, 1, 'last');
    n2 = i0 - 1 + find(diff(P(i0:end)) > 0, 1, 'first');
    side = P;
    if ~isempty(n1), side(n1:i0) = 0; else, side(1:i0) = 0; end
    if ~isempty(n2), side(i0:n2) = 0; else, side(i0:end) = 0; end
    psl = 10*log10(max(max(side), 1e-12) / P(i0));
end
