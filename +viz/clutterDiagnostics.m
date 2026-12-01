function fig = clutterDiagnostics(dg)
%CLUTTERDIAGNOSTICS Plots for metrics.clutterStats: CNR vs range, amplitude statistics,
%   a range-Doppler map with clutter, and sigma0 / K shape vs range.
    fig = figure('Name', 'Sea Clutter', 'Position', [60 60 1300 800]);
    subplot(2, 2, 1);
    plot(dg.R/1e3, util.db(dg.cnr_ana), 'LineWidth', 1.5);
    hold on;
    plot(dg.R/1e3, util.db(dg.cnr_emp), '.', 'MarkerSize', 4);
    grid on;
    xlim([dg.R_min dg.R(end)]/1e3);
    ylim([-40, max(10, 10*ceil(max(util.db(dg.cnr_ana(dg.R > dg.R_min)))/10))]);
    xlabel('Range (km)');
    ylabel('CNR (dB)');
    title(sprintf('Clutter-to-Noise per Pulse after Compression, SS %d %s', dg.ss, dg.pol));
    legend('Model', 'Simulated');

    subplot(2, 2, 2);
    semilogy(dg.z, dg.z_pdf_cell, 'k.', dg.z, dg.z_pdf, 'mo', 'MarkerSize', 5);
    hold on;
    semilogy(dg.z, dg.pdf_ray, 'b-', dg.z, dg.pdf_k_model, 'r-', dg.z, dg.pdf_k_fit, 'm--');
    grid on;
    ylim([1e-5 2]);
    xlabel('Amplitude / rms');
    ylabel('PDF');
    title(sprintf('Clutter Amplitude, %.1f-%.1f km', dg.z_window/1e3));
    legend('Simulated cell', 'After pulse compression', 'Rayleigh', ...
        sprintf('K, \\nu = %.2f (model)', dg.nu_model), sprintf('K, \\nu = %.2f (fit after PC)', dg.nu_fit));

    subplot(2, 2, 3);
    imagesc(dg.rd_vel, dg.R/1e3, dg.rd);
    axis xy;
    colorbar;
    clim([0 60]);
    ylim([dg.R_min dg.R(end)]/1e3);
    xlabel('Closing Velocity (m/s)');
    ylabel('Range (km)');
    title(sprintf('Range-Doppler Map at %.0f deg, before MTI (dB above noise)', dg.rd_az));

    subplot(2, 2, 4);
    yyaxis left;
    plot(dg.prof(:,1)/1e3, dg.prof(:,3), 'LineWidth', 1.5);
    ylabel('\sigma_0 (dB)');
    yyaxis right;
    semilogy(dg.prof(:,1)/1e3, dg.prof(:,4), 'LineWidth', 1.5);
    ylabel('K Shape \nu');
    grid on;
    xlabel('Range (km)');
    title(sprintf('%s \\sigma_0 and Ward K Shape vs Range (beam at 0 deg)', dg.model));
end
