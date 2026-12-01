function fig = waveforms(modes, hw)
%WAVEFORMS Compare pulse types: I/Q, phase, spectrogram and matched filter output.
%   viz.waveforms(modes, hw)  modes: struct array or cell of waveform.mode structs
%   viz.waveforms()           the four pulse types with default radar parameters
    if nargin == 0
        p = config.defaults();
        hw = config.derive(p);
        base = p.waveform.modes.search;
        types = {'LFM', 'phase', 'LFM+phase', 'stepped LFM'};
        modes = cell(1, numel(types));
        for k = 1:numel(types)
            modes{k} = base;
            modes{k}.type = types{k};
            modes{k}.taper = 'auto';
        end
    end
    if isstruct(modes)
        modes = num2cell(modes);
    end
    n = numel(modes);
    fig = figure('Name', 'Waveforms', 'Position', [30 30 380*n 950]);
    for k = 1:n
        m = modes{k};
        wf = waveform.design(m, hw, 'x');
        t = (0:wf.num_tx-1) / hw.fs;
        s = wf.tx;
        switch m.type
            case 'phase'
                name = sprintf('Phase (%s)', m.phase_code);
            case 'LFM+phase'
                name = sprintf('LFM + Stepped Phase (%d chips)', m.num_chips);
            case 'stepped LFM'
                name = ['Stepped LFM (' strjoin(arrayfun(@(k) sprintf('0\\rightarrow%gf', k), m.step_mult, ...
                    'UniformOutput', false), ', ') ')'];
            otherwise
                name = m.type;
        end

        subplot(4, n, k);
        plot(t*1e6, real(s), t*1e6, imag(s));
        grid on;
        xlabel('Time (\mus)');
        ylabel('Amplitude');
        title(sprintf('%s, %.0f \\mus, %.0f MHz', name, m.tau*1e6, m.B/1e6));
        legend('I', 'Q', 'Location', 'southeast');
        ylim([-1.3 1.3]);

        subplot(4, n, k+n);
        plot(t*1e6, unwrap(angle(s)));
        grid on;
        xlabel('Time (\mus)');
        ylabel('Phase (rad)');
        title('Unwrapped Phase');

        subplot(4, n, k+2*n);
        win_len = 24;
        if strcmp(m.type, 'LFM+phase')
            win_len = 8; % short chips need a short window to show the sub-chirps
        end
        [Sg, f_sg, t_sg] = waveform.spectrogram(s, hw.fs, win_len, 1, 256);
        imagesc(t_sg*1e6, f_sg/1e6, 20*log10(abs(Sg)/max(abs(Sg(:)))));
        axis xy;
        clim([-40 0]);
        xlim([t(1) t(end)]*1e6);
        xlabel('Time (\mus)');
        ylabel('Frequency (MHz)');
        title('Spectrogram (dB)');

        subplot(4, n, k+3*n);
        ac = abs(conv(s, conj(fliplr(wf.ref))));
        lag = (-(wf.num_tx-1):wf.num_tx-1) * hw.dR;
        plot(lag, 20*log10(ac/max(ac)));
        grid on;
        xlabel('Range Offset (m)');
        ylabel('Matched Filter Output (dB)');
        if strcmp(wf.taper, 'hamming')
            title(sprintf('Matched Filter (Hamming taper), PSL %.1f dB', util.db(wf.psl)));
        else
            title(sprintf('Matched Filter, PSL %.1f dB', util.db(wf.psl)));
        end
        xlim([-1000 1000]);
        ylim([-50 0]);
    end
    sgtitle('Waveform Options');
end
