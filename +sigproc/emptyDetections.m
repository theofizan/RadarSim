function dets = emptyDetections()
%EMPTYDETECTIONS 0 x 0 detection struct array, the processor's output format.
%   R         range (m), interpolated between bins
%   vel       closing velocity (m/s), positive inbound
%   snr       power over the CFAR noise estimate
%   az        monopulse azimuth (deg)
%   t         time of the detection (dwell center, s)
%   rbin      range bin (1-based)
%   dbin      Doppler bin (1-based, fftshifted)
%   beam_az   beam pointing azimuth (deg)
%   dwell_id  dwell that produced it
    dets = struct('R', {}, 'vel', {}, 'snr', {}, 'az', {}, 't', {}, 'rbin', {}, 'dbin', {}, ...
        'beam_az', {}, 'dwell_id', {});
end
