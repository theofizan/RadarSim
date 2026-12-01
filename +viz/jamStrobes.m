function fig = jamStrobes(scan, jam_az, label)
%JAMSTROBES Noise floor rise per search beam over the last scan, with the true jammer bearings.
    fig = figure('Name', 'Jam Strobes');
    [~, order] = sort(scan(:,2));
    stem(scan(order,2), scan(order,3), 'filled', 'DisplayName', 'Noise floor rise');
    hold on;
    for k = 1:numel(jam_az)
        xline(jam_az(k), 'm--', 'LineWidth', 1.2, 'HandleVisibility', 'off');
    end
    grid on;
    xlabel('Beam Azimuth (deg)');
    ylabel('Noise Floor Rise (dB)');
    title(['Jamming vs Beam, Last Scan' label], 'Interpreter', 'none');
    if ~isempty(jam_az)
        subtitle('dashed: true jammer bearing');
    end
end
