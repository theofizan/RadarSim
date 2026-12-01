classdef AntennaExplorer < handle
%ANTENNAEXPLORER Interactive antenna model and beam footprint explorer.
%   ex = viz.AntennaExplorer()              default radar
%   ex = viz.AntennaExplorer('baseline')    a scenario's radar and search raster
%
%   Controls: pattern model (Gaussian, aperture, array), beamwidth, sidelobe floor, array
%   elements / spacing / taper / element pattern / scan mode, scan angle, search sector and
%   beam spacing. Panels:
%     Patterns    one-way sum and difference (dB) for the beam at the chosen scan angle
%     Monopulse   ratio real(d/s) across the beam and its linear fit (the slope km)
%     Footprints  every search beam's 3 dB footprint on the map out to the instrumented
%                 range, the chosen beam highlighted; crossover loss between neighbors
%     Scan        beamwidth, monopulse slope and scan loss against scan angle (the
%                 calibration table the signal processor uses)
%   ex.set('radar.antenna.type', 'array', 'radar.antenna.elements', 24)  scripted changes
%   ex.overrides()   name-value pairs to pass to runScenario for the current settings

    properties (SetAccess = private)
        fig
        p           % current parameters
        hw          % derived hardware, including the antenna model
        scan = 0    % beam shown in the pattern panels (deg)
    end
    properties (Access = private)
        ax
        ui
        txt
    end

    methods
        function obj = AntennaExplorer(scn)
            if nargin < 1
                scn = struct('name', 'default');
            end
            obj.p = config.build(scn);
            obj.buildUi();
            obj.refresh();
        end

        function set(obj, varargin)
            obj.p = config.set(obj.p, varargin{:});
            config.validate(obj.p);
            obj.refresh();
        end

        function setScan(obj, az)
            obj.scan = az;
            obj.refresh();
        end

        function c = overrides(obj)
            a = obj.p.radar.antenna;
            c = {'radar.antenna.type', a.type, 'radar.antenna.elements', a.elements, ...
                'radar.antenna.spacing', a.spacing, 'radar.antenna.taper', a.taper, ...
                'radar.antenna.element_exp', a.element_exp, 'radar.antenna.scan', a.scan, ...
                'radar.beamwidth', obj.p.radar.beamwidth, 'radar.sidelobe_dB', obj.p.radar.sidelobe_dB, ...
                'sched.search_sector', obj.p.sched.search_sector, 'sched.beam_spacing', obj.p.sched.beam_spacing};
        end
    end

    methods (Access = private)
        function buildUi(obj)
            bg = [0.95 0.96 0.97];
            obj.fig = figure('Name', 'Antenna Explorer', 'NumberTitle', 'off', 'Color', bg, ...
                'Position', [60 60 1420 820]);
            x0 = 0.01; w = 0.15;
            row = @(k) 0.93 - (k-1)*0.062;
            lab = @(s, k) uicontrol(obj.fig, 'Style', 'text', 'String', s, 'Units', 'normalized', ...
                'Position', [x0 row(k)+0.028 w 0.022], 'HorizontalAlignment', 'left', 'BackgroundColor', bg);
            ctl = @(style, s, k, cb) uicontrol(obj.fig, 'Style', style, 'String', s, 'Units', 'normalized', ...
                'Position', [x0 row(k) w 0.03], 'Callback', cb);
            lab('Pattern model', 1);
            obj.ui.type = ctl('popupmenu', {'gaussian', 'aperture', 'array'}, 1, @(s, ~) obj.set('radar.antenna.type', s.String{s.Value}));
            lab('Beamwidth (deg): gaussian / aperture', 2);
            obj.ui.bw = ctl('edit', '', 2, @(s, ~) obj.set('radar.beamwidth', str2double(s.String)));
            lab('Sidelobe floor (dB): gaussian', 3);
            obj.ui.sl = ctl('edit', '', 3, @(s, ~) obj.set('radar.sidelobe_dB', str2double(s.String)));
            lab('Array elements', 4);
            obj.ui.n = ctl('edit', '', 4, @(s, ~) obj.set('radar.antenna.elements', round(str2double(s.String))));
            lab('Element spacing (wavelengths)', 5);
            obj.ui.d = ctl('edit', '', 5, @(s, ~) obj.set('radar.antenna.spacing', str2double(s.String)));
            lab('Taper', 6);
            obj.ui.taper = ctl('popupmenu', {'uniform', 'hamming', 'hann'}, 6, @(s, ~) obj.set('radar.antenna.taper', s.String{s.Value}));
            lab('Element pattern cos^n, n =', 7);
            obj.ui.q = ctl('edit', '', 7, @(s, ~) obj.set('radar.antenna.element_exp', str2double(s.String)));
            lab('Array scanning', 8);
            obj.ui.mode = ctl('popupmenu', {'electronic', 'mechanical'}, 8, @(s, ~) obj.set('radar.antenna.scan', s.String{s.Value}));
            lab('Beam shown (deg)', 9);
            obj.ui.scan = uicontrol(obj.fig, 'Style', 'slider', 'Min', -60, 'Max', 60, 'Value', 0, ...
                'Units', 'normalized', 'Position', [x0 row(9) w 0.03], 'Callback', @(s, ~) obj.setScan(round(s.Value)));
            lab('Search sector [min max] (deg)', 10);
            obj.ui.sec = ctl('edit', '', 10, @(s, ~) obj.set('sched.search_sector', str2num(s.String))); %#ok<ST2NM>
            lab('Beam spacing (deg), empty = beamwidth', 11);
            obj.ui.spc = ctl('edit', '', 11, @(s, ~) obj.set('sched.beam_spacing', str2num(s.String))); %#ok<ST2NM>
            uicontrol(obj.fig, 'Style', 'pushbutton', 'String', 'Print runScenario overrides', 'Units', 'normalized', ...
                'Position', [x0 row(12) w 0.035], 'Callback', @(~, ~) obj.printOverrides());
            obj.txt = uicontrol(obj.fig, 'Style', 'text', 'Units', 'normalized', 'Position', [x0 0.02 w 0.2], ...
                'HorizontalAlignment', 'left', 'BackgroundColor', [1 1 1], 'FontName', 'Consolas', 'FontSize', 9);

            obj.ax.pat = axes(obj.fig, 'Position', [0.21 0.57 0.36 0.38]);
            obj.ax.mono = axes(obj.fig, 'Position', [0.63 0.57 0.35 0.38]);
            obj.ax.foot = axes(obj.fig, 'Position', [0.21 0.07 0.36 0.40]);
            obj.ax.scan = axes(obj.fig, 'Position', [0.63 0.07 0.31 0.40]);
        end

        function refresh(obj)
            obj.hw = config.derive(obj.p);
            ant = obj.hw.ant;
            a = obj.p.radar.antenna;
            obj.ui.type.Value = find(strcmp(obj.ui.type.String, a.type));
            obj.ui.bw.String = num2str(obj.p.radar.beamwidth);
            obj.ui.sl.String = num2str(obj.p.radar.sidelobe_dB);
            obj.ui.n.String = num2str(a.elements);
            obj.ui.d.String = num2str(a.spacing);
            obj.ui.taper.Value = find(strcmp(obj.ui.taper.String, a.taper));
            obj.ui.q.String = num2str(a.element_exp);
            obj.ui.mode.Value = find(strcmp(obj.ui.mode.String, a.scan));
            obj.ui.scan.Value = obj.scan;
            obj.ui.sec.String = mat2str(obj.p.sched.search_sector);
            obj.ui.spc.String = mat2str(obj.p.sched.beam_spacing);

            % patterns at the chosen scan angle
            th = -90:0.05:90;
            [s, d] = antenna.pattern(ant, th, obj.scan);
            axh = obj.ax.pat;
            delete(findall(axh, 'Type', 'constantline')); % cla leaves reference lines behind
            cla(axh);
            plot(axh, th, 20*log10(abs(s) + 1e-9), 'LineWidth', 1.4, 'DisplayName', 'Sum');
            hold(axh, 'on');
            plot(axh, th, 20*log10(abs(d) + 1e-9), 'LineWidth', 1.1, 'DisplayName', 'Difference');
            yline(axh, 20*log10(max(abs(s)))-3, ':', '-3 dB', 'HandleVisibility', 'off');
            xline(axh, obj.scan, '--', 'HandleVisibility', 'off');
            grid(axh, 'on');
            ylim(axh, [-60 3]);
            xlim(axh, [-90 90]);
            xlabel(axh, 'Azimuth (deg)');
            ylabel(axh, 'One-way gain (dB)');
            title(axh, sprintf('%s pattern, beam at %+d deg', ant.type, obj.scan), 'FontWeight', 'normal');
            legend(axh, 'Location', 'southwest');

            % monopulse ratio across the beam
            [bw, km] = obj.calAt(obj.scan);
            off = linspace(-1, 1, 201) * bw;
            [s2, d2] = antenna.pattern(ant, obj.scan + off, obj.scan);
            r = real(d2 ./ s2);
            axh = obj.ax.mono;
            cla(axh);
            plot(axh, off/bw, r, 'LineWidth', 1.4, 'DisplayName', 'real(d/s)');
            hold(axh, 'on');
            plot(axh, off/bw, km*off/bw, '--', 'DisplayName', sprintf('Fit: k_m = %.2f per beamwidth', km));
            grid(axh, 'on');
            xlabel(axh, 'Target offset (beamwidths)');
            ylabel(axh, 'Monopulse ratio');
            title(axh, sprintf('Monopulse: estimate = beam + ratio x %.2f deg / %.2f', bw, km), 'FontWeight', 'normal');
            legend(axh, 'Location', 'northwest');

            % beam footprints of the search raster
            sched = scheduler.Scheduler(obj.p, obj.hw, waveform.WaveformManager(obj.p, obj.hw));
            wf = waveform.design(obj.p.waveform.modes.(obj.p.waveform.assign.search), obj.hw, 'search');
            Rk = wf.R_max/1e3;
            axh = obj.ax.foot;
            cla(axh);
            hold(axh, 'on');
            azs = sched.search_az;
            cols = [0.25 0.45 0.85; 0.95 0.55 0.15];
            for i = 1:numel(azs)
                b = obj.calAt(azs(i));
                aa = linspace(azs(i) - b/2, azs(i) + b/2, 30);
                fill(axh, [0 Rk*sind(aa) 0], [0 Rk*cosd(aa) 0], cols(mod(i, 2) + 1, :), ...
                    'FaceAlpha', 0.25, 'EdgeColor', cols(mod(i, 2) + 1, :)*0.7);
            end
            b = obj.calAt(obj.scan);
            aa = linspace(obj.scan - b/2, obj.scan + b/2, 30);
            plot(axh, [0 Rk*sind(aa) 0], [0 Rk*cosd(aa) 0], 'k-', 'LineWidth', 2);
            for rr = 5:5:Rk
                aa = linspace(-90, 90, 181);
                plot(axh, rr*sind(aa), rr*cosd(aa), ':', 'Color', [0.7 0.7 0.7]);
            end
            axis(axh, 'equal');
            xlim(axh, [-1 1]*Rk);
            ylim(axh, [0 1.05*Rk]);
            grid(axh, 'on');
            xlabel(axh, 'x (km)');
            ylabel(axh, 'y (km)');
            % crossover loss: two-way gain halfway between neighboring beams
            xo = NaN;
            if numel(azs) > 1
                mid = (azs(1:end-1) + azs(2:end))/2;
                g2 = arrayfun(@(k) abs(antenna.pattern(ant, mid(k), azs(k)))^4, 1:numel(mid));
                pk = arrayfun(@(k) abs(antenna.pattern(ant, azs(k), azs(k)))^4, 1:numel(mid));
                xo = 10*log10(min(g2 ./ pk));
            end
            title(axh, sprintf('%d search beams, %.1f deg apart: worst crossover loss %.1f dB (two-way)', ...
                numel(azs), mean(diff(azs)), -xo), 'FontWeight', 'normal');

            % against scan angle
            cal = ant.cal;
            loss = arrayfun(@(sa) -20*log10(max(abs(antenna.pattern(ant, sa, sa)), 1e-9)), cal(:,1));
            axh = obj.ax.scan;
            cla(axh);
            yyaxis(axh, 'left');
            plot(axh, cal(:,1), cal(:,2), 'o-', 'LineWidth', 1.3);
            ylabel(axh, 'Beamwidth (deg)');
            yyaxis(axh, 'right');
            plot(axh, cal(:,1), cal(:,3), 's-', 'LineWidth', 1.3);
            hold(axh, 'on');
            plot(axh, cal(:,1), loss, 'd--');
            ylabel(axh, 'k_m  /  scan loss (dB, one way)');
            hold(axh, 'off');
            grid(axh, 'on');
            xlabel(axh, 'Scan angle (deg)');
            title(axh, 'Calibration vs scan (used by the processor)', 'FontWeight', 'normal');
            legend(axh, {'Beamwidth', 'k_m', 'Scan loss'}, 'Location', 'north');

            obj.txt.String = sprintf(['Boresight beamwidth  %6.2f deg\nMonopulse slope km  %6.2f\n' ...
                'Peak sidelobe       %6.1f dB\nCrossover loss      %6.1f dB\nSearch beams        %6d\n' ...
                'Scan time           %6.0f ms'], ant.beamwidth, ant.km, ant.psl_dB, -xo, numel(azs), ...
                1e3*numel(azs)*wf.duration);
            drawnow limitrate;
        end

        function [bw, km] = calAt(obj, az)
            cal = obj.hw.ant.cal;
            bw = interp1(cal(:,1), cal(:,2), az, 'linear', 'extrap');
            km = interp1(cal(:,1), cal(:,3), az, 'linear', 'extrap');
        end

        function printOverrides(obj)
            c = obj.overrides();
            parts = cellfun(@(v) valueText(v), c, 'UniformOutput', false);
            fprintf('runScenario(name, %s)\n', strjoin(parts, ', '));
        end
    end
end

function s = valueText(v)
    if ischar(v)
        s = ['''' v ''''];
    else
        s = mat2str(v);
    end
end
