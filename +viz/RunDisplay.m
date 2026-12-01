classdef RunDisplay < handle
%RUNDISPLAY Fast run display: live window and/or MP4 video at a fixed update rate.
%   d = viz.RunDisplay(world, ctrl, scn, 'visible', true, 'video', 'run.mp4', 'fps', 10)
%   d.update(frame, t, det_log)      after each radar frame (draws at most once per period)
%   d.close()                        finish the video file
%   runScenario(..., 'sim.video', 'run.mp4') uses it; so does the live PPI ('sim.display', 'ppi').
%
%   Every graphics object is created once and then only has its data replaced, so a
%   refresh costs a few milliseconds and a 15 s run records in a few seconds. Panels:
%     PPI         coverage, truth trails, recent search detections (last 2 s), confirmed
%                 tracks with 10 s velocity leaders and IDs, tentative tracks, jam strobes,
%                 home-on-jam bearing, and translucent footprints of the beams used in the
%                 last frame (search gray, track orange, home-on-jam magenta). In a video, a
%                 frame that spans several ticks (a search segment on the 10 Hz dwell clock)
%                 is replayed dwell by dwell with the running beam highlighted
%     Range-Doppler  the frame's search dwell with the strongest detection, dB over noise
%     Timeline    beam azimuth of every dwell in the last 2 s
%   Header: scenario, time, confirmed tracks, dwells, radar time split.

    properties (SetAccess = private)
        fig
        frames = 0          % frames drawn
        period              % simulated seconds between frames
    end
    properties (Access = private)
        world
        ctrl
        name
        R_max
        writer = []
        h                   % graphics handles
        tick = -1          % last 1/period tick drawn
        tl = zeros(0, 3)    % timeline buffer: t, az, type (1 search, 2 track, 3 hoj)
        busy = [0 0 0]      % radar time per dwell type since the start
    end

    methods
        function obj = RunDisplay(world, ctrl, scn, varargin)
            o = struct('visible', true, 'video', '', 'fps', 10, 'period', 0.1, 'size', [1280 720]);
            for i = 1:2:numel(varargin)
                o.(varargin{i}) = varargin{i+1};
            end
            obj.world = world;
            obj.ctrl = ctrl;
            obj.name = scn.name;
            obj.period = o.period;
            obj.R_max = ctrl.wfm.forDwell('search').R_max;
            vis = 'off';
            if o.visible
                vis = 'on';
            end
            obj.fig = figure('Name', ['Run: ' scn.name], 'NumberTitle', 'off', 'Visible', vis, ...
                'Color', 'w', 'Units', 'pixels', 'Position', [40 40 o.size], 'Resize', 'off');
            if ~o.visible
                % off-screen capture goes through the print path: the cheapest settings
                obj.fig.Renderer = 'painters';
                obj.fig.GraphicsSmoothing = 'off';
            end
            obj.build();
            if ~isempty(o.video)
                try
                    obj.writer = VideoWriter(o.video, 'MPEG-4');
                    obj.writer.Quality = 97;   % thin markers ghost at lower quality
                catch
                    obj.writer = VideoWriter(o.video, 'Motion JPEG AVI'); % no MPEG-4 encoder here
                end
                obj.writer.FrameRate = o.fps;
                open(obj.writer);
            end
        end

        function update(obj, frame, t, det_log, force)
            % draw on every 1/period tick of simulated time; when a radar frame spans several
            % ticks the image is repeated so the video plays back in real time at fps = 1/period
            for r = frame.dwells
                code = find(strcmp(r.dwell.type, {'search', 'track', 'hoj'}));
                obj.tl(end+1,:) = [r.dwell.t0, r.dwell.az, code];
                obj.busy(code) = obj.busy(code) + r.dwell.duration;
            end
            if nargin < 5
                force = false;
            end
            tk = floor(t / obj.period + 1e-9);
            if ~isvalid(obj.fig) || (~force && tk <= obj.tick)
                return
            end
            reps = min(max(tk - obj.tick, 1), 10);
            first = obj.tick + 1;
            obj.tick = tk;
            obj.draw(frame, t, det_log);
            if ~isempty(obj.writer)
                % a radar frame spanning several ticks (a search segment on the 10 Hz dwell
                % clock) is replayed dwell by dwell: one image per tick, each showing the beam,
                % range-Doppler map and timeline of the dwell that was running at that time
                for i = 1:reps
                    if reps > 1
                        obj.showDwell(frame, (first + i - 1) * obj.period);
                    end
                    writeVideo(obj.writer, getframe(obj.fig));
                end
                obj.frames = obj.frames + reps;
            else
                drawnow limitrate;
                obj.frames = obj.frames + 1;
            end
        end

        function close(obj)
            if ~isempty(obj.writer)
                close(obj.writer);
                obj.writer = [];
            end
        end

        function delete(obj)
            obj.close();
        end
    end

    methods (Access = private)
        function build(obj)
            ctrl = obj.ctrl; %#ok<*PROPLC,*PROP> local alias of the property, for brevity
            Rk = obj.R_max / 1e3;
            az = ctrl.sched.search_az;
            bw = ctrl.hw.beamwidth;
            a = linspace(az(1) - bw/2, az(end) + bw/2, 200);

            % PPI
            ax = axes(obj.fig, 'Position', [0.04 0.07 0.50 0.84]);
            hold(ax, 'on');
            plot(ax, [0 Rk*sind(a) 0], [0 Rk*cosd(a) 0], 'Color', [0.65 0.65 0.65]);
            for r = 5:5:Rk
                plot(ax, r*sind(a), r*cosd(a), ':', 'Color', [0.85 0.85 0.85]);
            end
            obj.h.beams = patch(ax, 'Faces', [], 'Vertices', zeros(0, 2), 'FaceVertexCData', zeros(0, 3), ...
                'FaceColor', 'flat', 'EdgeColor', 'none', 'FaceAlpha', 'flat', ...
                'FaceVertexAlphaData', zeros(0, 1), 'AlphaDataMapping', 'none');
            obj.h.strobe = plot(ax, NaN, NaN, '-', 'Color', [1 0 1], 'LineWidth', 2);
            obj.h.hoj = plot(ax, NaN, NaN, '--', 'Color', [0.6 0 0.6], 'LineWidth', 1.5);
            obj.h.dets = plot(ax, NaN, NaN, '.', 'Color', [0.3 0.5 0.9], 'MarkerSize', 6);
            obj.h.truth = plot(ax, NaN, NaN, '--', 'Color', [0.2 0.2 0.2]);
            obj.h.heads = plot(ax, NaN, NaN, '^', 'Color', 'k', 'MarkerFaceColor', 'k', 'MarkerSize', 5);
            obj.h.tent = plot(ax, NaN, NaN, '.', 'Color', [0.1 0.7 0.1], 'MarkerSize', 6);
            obj.h.trk = plot(ax, NaN, NaN, '-', 'Color', [0.85 0 0], 'LineWidth', 1.6);
            obj.h.lead = plot(ax, NaN, NaN, '-', 'Color', [0.85 0 0], 'LineWidth', 0.75);
            obj.h.trkhead = plot(ax, NaN, NaN, 'o', 'Color', [0.85 0 0], 'MarkerSize', 5);
            n = numel(obj.world.targets);
            obj.h.tlabel = gobjects(1, n);
            for k = 1:n
                obj.h.tlabel(k) = text(ax, NaN, NaN, [' ' obj.world.targets(k).name], 'FontSize', 8);
            end
            obj.h.ids = gobjects(1, 40);
            for k = 1:40
                obj.h.ids(k) = text(ax, NaN, NaN, '', 'FontSize', 7, 'Color', [0.7 0 0], ...
                    'HorizontalAlignment', 'right', 'VerticalAlignment', 'top');
            end
            axis(ax, 'equal');
            xlim(ax, [-0.75 0.75]*Rk);
            ylim(ax, [0 Rk]);
            grid(ax, 'on');
            xlabel(ax, 'x (km)');
            ylabel(ax, 'y (km)');
            legend(ax, [obj.h.dets obj.h.truth obj.h.trk obj.h.tent obj.h.strobe], ...
                {'Detections (2 s)', 'Truth', 'Confirmed tracks', 'Tentative', 'Jam strobes'}, ...
                'Location', 'southwest', 'FontSize', 8, 'AutoUpdate', 'off');
            obj.h.ax_ppi = ax;

            % range-Doppler
            wf = ctrl.wfm.forDwell('search');
            ax = axes(obj.fig, 'Position', [0.60 0.47 0.37 0.42]);
            obj.h.rd = imagesc(ax, wf.vel, (0:wf.num_samples-1)*wf.dR/1e3, zeros(wf.num_samples, wf.M));
            axis(ax, 'xy');
            clim(ax, [0 45]);
            cb = colorbar(ax);
            cb.Label.String = 'dB over noise';
            hold(ax, 'on');
            obj.h.rddet = plot(ax, NaN, NaN, 'wo', 'MarkerSize', 7, 'LineWidth', 1.2);
            xlabel(ax, 'Closing velocity (m/s)');
            ylabel(ax, 'Range (km)');
            obj.h.rdtitle = title(ax, 'Range-Doppler', 'FontWeight', 'normal');
            obj.h.ax_rd = ax;

            % timeline
            ax = axes(obj.fig, 'Position', [0.60 0.07 0.37 0.28]);
            hold(ax, 'on');
            obj.h.tl(1) = plot(ax, NaN, NaN, '.', 'Color', [0.6 0.6 0.6], 'MarkerSize', 6);
            obj.h.tl(2) = plot(ax, NaN, NaN, 'o', 'Color', [0.85 0.33 0.1], 'MarkerFaceColor', [0.85 0.33 0.1], 'MarkerSize', 3);
            obj.h.tl(3) = plot(ax, NaN, NaN, '^', 'Color', [0.8 0 0.8], 'MarkerFaceColor', [0.8 0 0.8], 'MarkerSize', 3);
            grid(ax, 'on');
            ylim(ax, [-60 60]);
            xlabel(ax, 'Time (s)');
            ylabel(ax, 'Beam az (deg)');
            title(ax, 'Beam timeline (last 2 s)', 'FontWeight', 'normal');
            legend(ax, {'Search', 'Track', 'Home-on-jam'}, 'Location', 'eastoutside', 'FontSize', 7, 'AutoUpdate', 'off');
            obj.h.ax_tl = ax;

            obj.h.hdr = annotation(obj.fig, 'textbox', [0.01 0.93 0.98 0.06], 'String', '', ...
                'EdgeColor', 'none', 'FontSize', 11, 'FontWeight', 'bold', 'Interpreter', 'none');
        end

        function draw(obj, frame, t, det_log)
            ctrl = obj.ctrl;
            hw = ctrl.hw;

            % beam footprints of this frame: 3 dB wedges out to R_max
            nd = numel(frame.dwells);
            V = zeros(0, 2);
            F = zeros(nd, 12);
            C = zeros(nd, 3);
            cols = [0.5 0.5 0.5; 1 0.45 0; 0.8 0 0.8];
            Rk = obj.R_max / 1e3;
            for i = 1:nd
                d = frame.dwells(i).dwell;
                bw = interp1(hw.ant.cal(:,1), hw.ant.cal(:,2), d.az, 'linear', 'extrap'); % broadens with scan
                a = linspace(d.az - bw/2, d.az + bw/2, 11);
                F(i,:) = size(V, 1) + (1:12);
                V = [V; 0 0; Rk*sind(a(:)) Rk*cosd(a(:))]; %#ok<AGROW>
                C(i,:) = cols(strcmp(d.type, {'search', 'track', 'hoj'}), :);
            end
            set(obj.h.beams, 'Vertices', V, 'Faces', F, 'FaceVertexCData', C, ...
                'FaceVertexAlphaData', repmat(0.18, nd, 1));

            % truth
            n = numel(obj.world.targets);
            X = cell(1, n); Y = X;
            heads = NaN(2, n);
            for k = 1:n
                tg = obj.world.targets(k);
                if t < tg.t_on
                    set(obj.h.tlabel(k), 'Position', [NaN NaN]);
                    continue
                end
                p = scene.targetState(tg, linspace(tg.t_on, min(t, tg.t_off), 30)) / 1e3;
                X{k} = [p(1,:) NaN];
                Y{k} = [p(2,:) NaN];
                heads(:,k) = p(:,end);
                set(obj.h.tlabel(k), 'Position', [p(1,end) p(2,end)]);
            end
            set(obj.h.truth, 'XData', [X{:}], 'YData', [Y{:}]);
            set(obj.h.heads, 'XData', heads(1,:), 'YData', heads(2,:));

            % recent detections
            recent = det_log(det_log(:,1) > t - 2, :);
            set(obj.h.dets, 'XData', recent(:,2)/1e3, 'YData', recent(:,3)/1e3);

            % tracks (confirmed: one NaN-separated line for all of them)
            trks = ctrl.tm.tracks;
            conf = trks([trks.confirmed]);
            tent = trks(~[trks.confirmed]);
            TX = cell(1, numel(conf)); TY = TX; LX = TX; LY = TX;
            hx = NaN(1, numel(conf)); hy = hx;
            for k = 1:numel(conf)
                hh = conf(k).hist(conf(k).hist(:,6) == 1, :);
                TX{k} = [hh(:,2)'/1e3 NaN];
                TY{k} = [hh(:,4)'/1e3 NaN];
                e = hh(end,:);
                LX{k} = [e(2) e(2) + 10*e(3) NaN]/1e3;
                LY{k} = [e(4) e(4) + 10*e(5) NaN]/1e3;
                hx(k) = e(2)/1e3;
                hy(k) = e(4)/1e3;
            end
            set(obj.h.trk, 'XData', [TX{:}], 'YData', [TY{:}]);
            set(obj.h.lead, 'XData', [LX{:}], 'YData', [LY{:}]);
            set(obj.h.trkhead, 'XData', hx, 'YData', hy);
            for k = 1:numel(obj.h.ids)
                if k <= numel(conf)
                    set(obj.h.ids(k), 'Position', [hx(k) hy(k)], 'String', sprintf('%d', conf(k).id));
                else
                    set(obj.h.ids(k), 'Position', [NaN NaN]);
                end
            end
            if isempty(tent)
                set(obj.h.tent, 'XData', NaN, 'YData', NaN);
            else
                xt = arrayfun(@(s) s.x(1), tent);
                yt = arrayfun(@(s) s.x(3), tent);
                set(obj.h.tent, 'XData', xt/1e3, 'YData', yt/1e3);
            end

            % jam strobes and home-on-jam
            scan = ctrl.lastScan();
            SX = []; SY = [];
            if ~isempty(scan)
                fl = max(median(scan(:,3)), 0);
                s = scan(scan(:,3) > 3 & scan(:,3) - fl > 6, 2);
                SX = reshape([zeros(numel(s), 1) Rk*sind(s) NaN(numel(s), 1)]', 1, []);
                SY = reshape([zeros(numel(s), 1) Rk*cosd(s) NaN(numel(s), 1)]', 1, []);
            end
            set(obj.h.strobe, 'XData', [SX NaN], 'YData', [SY NaN]);
            if isfinite(frame.hoj_az)
                set(obj.h.hoj, 'XData', [0 Rk*sind(frame.hoj_az)], 'YData', [0 Rk*cosd(frame.hoj_az)]);
            else
                set(obj.h.hoj, 'XData', NaN, 'YData', NaN);
            end

            % range-Doppler of the most interesting search dwell
            types = arrayfun(@(r) r.dwell.type, frame.dwells, 'UniformOutput', false);
            srch = find(strcmp(types, 'search'));
            if ~isempty(srch)
                best = arrayfun(@(r) max([r.dets.snr, 0]), frame.dwells(srch));
                [~, i] = max(best);
                obj.showRangeDoppler(frame.dwells(srch(i)));
            end

            % timeline
            obj.tl = obj.tl(obj.tl(:,1) >= t - 2, :);
            for c = 1:3
                s = obj.tl(:,3) == c;
                set(obj.h.tl(c), 'XData', obj.tl(s,1), 'YData', obj.tl(s,2));
            end
            xlim(obj.h.ax_tl, [t - 2, t + 1e-6]);

            share = 100 * obj.busy / max(sum(obj.busy), eps);
            obj.h.hdr.String = sprintf(['%s    t = %5.1f s    %d confirmed tracks    %d dwells    ' ...
                'radar time: search %.0f%%  track %.0f%%  HOJ %.0f%%'], obj.name, t, numel(conf), ...
                ctrl.sched.num_dwells, share);
        end

        function showDwell(obj, frame, tau)
            % the frame as it stood at time tau: its running dwell's beam highlighted, that
            % dwell's range-Doppler map, the timeline up to tau
            t0 = arrayfun(@(r) r.dwell.t0, frame.dwells);
            i = find(t0 <= tau - obj.period/2 + 1e-9, 1, 'last');
            if isempty(i)
                i = 1;
            end
            alpha = repmat(0.05, numel(frame.dwells), 1);
            alpha(i) = 0.45;
            set(obj.h.beams, 'FaceVertexAlphaData', alpha);
            obj.showRangeDoppler(frame.dwells(i));
            for c = 1:3
                s = obj.tl(:,3) == c & obj.tl(:,1) <= tau;
                set(obj.h.tl(c), 'XData', obj.tl(s,1), 'YData', obj.tl(s,2));
            end
            xlim(obj.h.ax_tl, [tau - 2, tau + 1e-6]);
            obj.h.hdr.String = regexprep(obj.h.hdr.String, 't = +[\d.]+ s', sprintf('t = %5.1f s', tau));
        end

        function showRangeDoppler(obj, rec)
            ctrl = obj.ctrl; %#ok<*PROPLC>
            wf = ctrl.wfm.get(rec.dwell.mode);
            if size(rec.P, 1) == size(obj.h.rd.CData, 1) && size(rec.P, 2) == size(obj.h.rd.CData, 2)
                set(obj.h.rd, 'CData', util.db(rec.P / ctrl.proc.cal.(wf.name)));
            end
            if isempty(rec.dets)
                set(obj.h.rddet, 'XData', NaN, 'YData', NaN);
            else
                set(obj.h.rddet, 'XData', [rec.dets.vel], 'YData', [rec.dets.R]/1e3);
            end
            obj.h.rdtitle.String = sprintf('Range-Doppler, beam %+.0f deg (%s)', rec.dwell.az, rec.dwell.type);
        end
    end
end
