function fig = rangeDoppler(rec, wf, noise_ref, zoom_km)
%RANGEDOPPLER Range-Doppler map of one dwell with its CFAR detections.
%   viz.rangeDoppler(rec, wf, noise_ref, zoom_km)
%     rec        dwell record from RadarController (P, dets, dwell)
%     noise_ref  calibrated noise floor (map is shown in dB above it)
%     zoom_km    +/- range window around the strongest detection (km), [] for all
    if nargin < 4
        zoom_km = 2;
    end
    fig = figure('Name', 'Range-Doppler');
    R = (0:size(rec.P, 1)-1) * wf.dR / 1e3;
    imagesc(wf.vel, R, util.db(rec.P / noise_ref));
    axis xy;
    cb = colorbar;
    cb.Label.String = 'dB above noise';
    clim([0 50]);
    hold on;
    if ~isempty(rec.dets)
        plot([rec.dets.vel], [rec.dets.R]/1e3, 'wo', 'MarkerSize', 10, 'LineWidth', 1.5);
        legend('CFAR Detections', 'TextColor', 'w', 'Color', 'none');
        if ~isempty(zoom_km)
            [~, i] = max([rec.dets.snr]);
            ylim(rec.dets(i).R/1e3 + [-zoom_km zoom_km]);
        end
    end
    xlabel('Closing Velocity (m/s)');
    ylabel('Range (km)');
    title(sprintf('Range-Doppler Map, %s Beam at %.0f deg (%s mode)', rec.dwell.type, rec.dwell.az, ...
        rec.dwell.mode), 'Interpreter', 'none');
end
