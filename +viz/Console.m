classdef Console < handle
%CONSOLE Live operator display: PPI, range-Doppler, A-scope, beam timeline and track table.
%   con = viz.Console(world, ctrl, scn)      opens the window
%   con.update(frame, t, det_log)            redraw after a radar frame
%   runScenario(name, 'sim.display', 'console') uses it as the live display.
%
%   Panels
%     PPI            truth, search detections, confirmed tracks with velocity leaders, jam
%                    strobes and the home-on-jam bearing (viz.ppi)
%     Range-Doppler  the frame's search dwell with the strongest detection (else its last),
%                    dB over the calibrated noise floor, with its CFAR detections
%     A-scope        that dwell's strongest Doppler bin per range cell
%     Timeline       beam azimuth of the last 2 s of dwells (search, track, home-on-jam)
%     Tracks         confirmed tracks: range, azimuth, speed, course, closing velocity, age

    properties (SetAccess = private)
        fig
    end
    properties (Access = private)
        world
        ctrl
        ax_ppi
        ax_rd
        ax_as
        ax_tl
        tbl
        hdr
        img_rd
        det_rd
        line_as
        R_max
        name
        tl_log = zeros(0, 3) % t, az, type (1 search, 2 track, 3 hoj)
    end

    methods
        function obj = Console(world, ctrl, scn)
            obj.world = world;
            obj.ctrl = ctrl;
            obj.R_max = ctrl.wfm.forDwell('search').R_max;
            obj.name = scn.name;
            obj.fig = figure('Name', ['Radar Console: ' scn.name], 'NumberTitle', 'off', ...
                'Position', [40 40 1480 860], 'Color', [0.94 0.95 0.96]);
            obj.hdr = uicontrol(obj.fig, 'Style', 'text', 'Units', 'normalized', ...
                'Position', [0.01 0.955 0.98 0.035], 'FontSize', 11, 'FontWeight', 'bold', ...
                'HorizontalAlignment', 'left', 'BackgroundColor', [0.94 0.95 0.96], ...
                'String', sprintf('%s: %s', scn.name, scn.description));
            obj.ax_ppi = axes(obj.fig, 'Position', [0.04 0.34 0.42 0.6]);
            obj.ax_rd = axes(obj.fig, 'Position', [0.53 0.62 0.2 0.31]);
            obj.ax_as = axes(obj.fig, 'Position', [0.78 0.62 0.2 0.31]);
            obj.ax_tl = axes(obj.fig, 'Position', [0.53 0.36 0.45 0.18]);
            obj.tbl = uitable(obj.fig, 'Units', 'normalized', 'Position', [0.04 0.02 0.94 0.25], ...
                'ColumnName', {'Track', 'Range (km)', 'Azimuth (deg)', 'Speed (m/s)', 'Course (deg)', ...
                'Closing (m/s)', 'Updates', 'Last update (s ago)', 'Maneuver prob'}, 'RowName', [], ...
                'ColumnFormat', {'numeric', 'bank', 'bank', 'numeric', 'numeric', 'numeric', 'numeric', ...
                'bank', 'bank'}, 'ColumnWidth', repmat({150}, 1, 9));

            wf = ctrl.wfm.forDwell('search');
            R = (0:wf.num_samples-1) * wf.dR / 1e3;
            obj.img_rd = imagesc(obj.ax_rd, wf.vel, R, zeros(wf.num_samples, wf.M));
            axis(obj.ax_rd, 'xy');
            clim(obj.ax_rd, [0 50]);
            colorbar(obj.ax_rd);
            hold(obj.ax_rd, 'on');
            obj.det_rd = plot(obj.ax_rd, NaN, NaN, 'wo', 'MarkerSize', 8, 'LineWidth', 1.2);
            xlabel(obj.ax_rd, 'Closing Velocity (m/s)');
            ylabel(obj.ax_rd, 'Range (km)');
            title(obj.ax_rd, 'Range-Doppler (dB over noise)');

            obj.line_as = plot(obj.ax_as, R, zeros(size(R)), 'Color', [0 0.45 0.2]);
            grid(obj.ax_as, 'on');
            xlim(obj.ax_as, [0 R(end)]);
            ylim(obj.ax_as, [-5 60]);
            xlabel(obj.ax_as, 'Range (km)');
            ylabel(obj.ax_as, 'dB over noise');
            title(obj.ax_as, 'A-scope (peak over Doppler)');
        end

        function tf = isOpen(obj)
            tf = isvalid(obj.fig);
        end

        function update(obj, frame, t, det_log)
            if ~obj.isOpen()
                return
            end
            ctrl = obj.ctrl; %#ok<*PROPLC> local alias of the property, for brevity
            viz.ppi(obj.ax_ppi, obj.world, ctrl.tm.displayTracks(), det_log, t, ctrl.sched.search_az, ...
                obj.R_max, ctrl.lastScan(), frame.hoj_az);

            % search dwell with the strongest detection this frame, else the last one
            types = arrayfun(@(r) r.dwell.type, frame.dwells, 'UniformOutput', false);
            srch = find(strcmp(types, 'search'));
            k = [];
            if ~isempty(srch)
                k = srch(end);
                best = arrayfun(@(r) max([r.dets.snr, 0]), frame.dwells(srch));
                if max(best) > 0
                    [~, i] = max(best);
                    k = srch(i);
                end
            end
            if ~isempty(k)
                rec = frame.dwells(k);
                wf = ctrl.wfm.get(rec.dwell.mode);
                Pdb = util.db(rec.P / ctrl.proc.cal.(wf.name));
                set(obj.img_rd, 'CData', Pdb);
                if isempty(rec.dets)
                    set(obj.det_rd, 'XData', NaN, 'YData', NaN);
                else
                    set(obj.det_rd, 'XData', [rec.dets.vel], 'YData', [rec.dets.R]/1e3);
                end
                title(obj.ax_rd, sprintf('Range-Doppler, beam %+.0f deg (dB over noise)', rec.dwell.az));
                set(obj.line_as, 'YData', max(Pdb, [], 2));
            end

            % timeline: last 2 s
            code = struct('search', 1, 'track', 2, 'hoj', 3);
            for r = frame.dwells
                obj.tl_log(end+1,:) = [r.dwell.t0, r.dwell.az, code.(r.dwell.type)];
            end
            obj.tl_log = obj.tl_log(obj.tl_log(:,1) >= t - 2, :);
            L = obj.tl_log;
            cla(obj.ax_tl);
            hold(obj.ax_tl, 'on');
            sty = {'.', [0.6 0.6 0.6]; 'o', [0.85 0.33 0.1]; '^', [0.8 0 0.8]};
            nm = {'Search', 'Track', 'Home-on-jam'};
            for c = 1:3
                s = L(:,3) == c;
                if any(s)
                    plot(obj.ax_tl, L(s,1), L(s,2), sty{c,1}, 'Color', sty{c,2}, 'MarkerSize', 5, ...
                        'MarkerFaceColor', sty{c,2}, 'DisplayName', nm{c});
                end
            end
            grid(obj.ax_tl, 'on');
            xlim(obj.ax_tl, [t - 2, t]);
            ylim(obj.ax_tl, [-60 60]);
            xlabel(obj.ax_tl, 'Time (s)');
            ylabel(obj.ax_tl, 'Beam az (deg)');
            title(obj.ax_tl, 'Beam Timeline (last 2 s)');
            legend(obj.ax_tl, 'Location', 'eastoutside');

            % track table
            trk = ctrl.tm.tracks([ctrl.tm.tracks.confirmed]);
            rows = cell(numel(trk), 9);
            for i = 1:numel(trk)
                x = trk(i).x;
                [R, az] = util.xy2polar(x(1), x(3));
                [spd, crs] = util.xy2polar(x(2), x(4));
                closing = -(x(1)*x(2) + x(3)*x(4)) / R;
                pm = trk(i).hist(end, end);
                rows(i,:) = {trk(i).id, round(R/1e3, 2), round(az, 1), round(spd), round(mod(crs, 360)), ...
                    round(closing), size(trk(i).hist, 1), round(t - trk(i).t, 2), round(pm, 2)};
            end
            set(obj.tbl, 'Data', rows);
            set(obj.hdr, 'String', sprintf('%s   |   t = %5.1f s   |   %d confirmed tracks   |   %d dwells   |   revisits: %s', ...
                obj.name, t, numel(trk), ctrl.sched.num_dwells, ctrl.sched.revisit));
        end
    end
end
