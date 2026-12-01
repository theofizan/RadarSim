classdef ScenarioEditor < handle
%SCENARIOEDITOR Point-and-click scenario geometry: draw target paths on the coverage map.
%   ed = viz.ScenarioEditor()             empty scenario
%   ed = viz.ScenarioEditor('crossing')   start from an existing scenario's settings
%
%   Mouse: left click adds a point to the current target's path; right click (or the
%   'New target' button) starts the next target. The panel sets the current target's name,
%   speed, RCS, Swerling case, altitude and start time. Buttons: undo point, delete target,
%   preview (viz.scenario), run (runScenario), save JSON (scenarios.toFile format).
%
%   Everything is also scriptable, which is how the tests drive it:
%     ed.addPoint(x, y)        (m) add a path point to the current target
%     ed.newTarget()           finish the current target, start another
%     ed.setProperty('speed', 220)   'name', 'speed', 'rcs', 'swerling', 'alt', 't_on'
%     scn = ed.scenario()      the scenario struct (runScenario / viz.scenario take it)
%     ed.save('my_case.json')
%   A target with one point is stationary there; with more, it flies the path at its speed.

    properties (SetAccess = private)
        fig
        tgts            % struct array: name, pts (n x 2, m), speed, rcs, swerling, alt, t_on
        cur = 1         % index of the target being edited
        base            % scenario whose parameters (sector, environment...) are kept
    end
    properties (Access = private)
        ax
        ui              % struct of uicontrol handles
        R_max
    end

    methods
        function obj = ScenarioEditor(scn)
            if nargin < 1
                scn = struct('name', 'edited', 'description', 'Drawn with viz.ScenarioEditor.');
            elseif ischar(scn) || isstring(scn)
                scn = scenarios.load(scn);
            end
            obj.base = scenarios.normalize(scn);
            obj.base.targets = obj.base.targets([]);
            [p, ~] = config.build(obj.base);
            hw = config.derive(p);
            wf = waveform.design(p.waveform.modes.(p.waveform.assign.search), hw, 'search');
            obj.R_max = wf.R_max;
            obj.tgts = obj.blankTarget(1);
            obj.buildUi(p, wf);
            obj.redraw();
        end

        function addPoint(obj, x, y)
            obj.tgts(obj.cur).pts(end+1,:) = [x y];
            obj.redraw();
        end

        function undoPoint(obj)
            if ~isempty(obj.tgts(obj.cur).pts)
                obj.tgts(obj.cur).pts(end,:) = [];
            end
            obj.redraw();
        end

        function newTarget(obj)
            if isempty(obj.tgts(obj.cur).pts)
                return % nothing drawn yet: keep editing this one
            end
            obj.tgts(end+1) = obj.blankTarget(numel(obj.tgts) + 1);
            obj.cur = numel(obj.tgts);
            obj.syncPanel();
            obj.redraw();
        end

        function deleteTarget(obj)
            obj.tgts(obj.cur) = [];
            if isempty(obj.tgts)
                obj.tgts = obj.blankTarget(1);
            end
            obj.cur = numel(obj.tgts);
            obj.syncPanel();
            obj.redraw();
        end

        function setProperty(obj, name, value)
            if ~any(strcmp(name, {'name', 'speed', 'rcs', 'swerling', 'alt', 't_on'}))
                error('viz:ScenarioEditor', 'Unknown target property ''%s''.', name);
            end
            obj.tgts(obj.cur).(name) = value;
            obj.syncPanel();
            obj.redraw();
        end

        function scn = scenario(obj)
            scn = obj.base;
            drawn = obj.tgts(arrayfun(@(t) ~isempty(t.pts), obj.tgts));
            list = cell(numel(drawn), 1);
            for k = 1:numel(drawn)
                t = drawn(k);
                common = {'name', t.name, 'rcs', t.rcs, 'swerling', t.swerling, 'alt', t.alt, 't_on', t.t_on};
                if size(t.pts, 1) == 1
                    list{k} = scene.target('pos', t.pts, common{:});
                else
                    list{k} = scene.target('path', t.pts, 'speed', t.speed, common{:});
                end
            end
            scn.targets = [list{:}]';
            scn = scenarios.normalize(scn);
        end

        function save(obj, file)
            scenarios.toFile(obj.scenario(), file);
        end
    end

    methods (Access = private)
        function t = blankTarget(~, k)
            t = struct('name', sprintf('T%d', k), 'pts', zeros(0, 2), 'speed', 200, 'rcs', 1, ...
                'swerling', 0, 'alt', 1000, 't_on', 0);
        end

        function buildUi(obj, p, wf)
            bg = [0.95 0.96 0.97];
            obj.fig = figure('Name', 'Scenario Editor', 'NumberTitle', 'off', 'Color', bg, ...
                'Position', [80 80 1150 720], 'WindowButtonDownFcn', @(~, ~) obj.onClick());
            obj.ax = axes(obj.fig, 'Position', [0.06 0.08 0.62 0.86]);
            Rk = wf.R_max / 1e3;
            sec = p.sched.search_sector;
            a = linspace(sec(1), sec(2), 200);
            hold(obj.ax, 'on');
            fill(obj.ax, [0 Rk*sind(a) 0], [0 Rk*cosd(a) 0], [0.92 0.95 0.99], 'EdgeColor', [0.6 0.6 0.6], ...
                'HitTest', 'off');
            for r = 5:5:Rk
                plot(obj.ax, r*sind(a), r*cosd(a), ':', 'Color', [0.7 0.7 0.7], 'HitTest', 'off');
            end
            plot(obj.ax, 0, 0, 'ks', 'MarkerFaceColor', 'k', 'HitTest', 'off');
            axis(obj.ax, 'equal');
            xlim(obj.ax, [-0.8 0.8]*Rk);
            ylim(obj.ax, [-0.05 1.05]*Rk);
            grid(obj.ax, 'on');
            xlabel(obj.ax, 'x (km)');
            ylabel(obj.ax, 'y (km)');
            title(obj.ax, 'Left click: add path point   Right click: next target');

            x0 = 0.72; w = 0.25; h = 0.045;
            mk = @(style, str, y, cb) uicontrol(obj.fig, 'Style', style, 'String', str, 'Units', 'normalized', ...
                'Position', [x0 y w h], 'Callback', cb, 'FontSize', 10);
            lab = @(str, y) uicontrol(obj.fig, 'Style', 'text', 'String', str, 'Units', 'normalized', ...
                'Position', [x0 y w 0.03], 'HorizontalAlignment', 'left', 'BackgroundColor', bg, 'FontSize', 9);
            lab('Name', 0.90);           obj.ui.name = mk('edit', '', 0.86, @(s, ~) obj.setProperty('name', s.String));
            lab('Speed (m/s)', 0.81);    obj.ui.speed = mk('edit', '', 0.77, @(s, ~) obj.setProperty('speed', str2double(s.String)));
            lab('RCS (m^2)', 0.72);      obj.ui.rcs = mk('edit', '', 0.68, @(s, ~) obj.setProperty('rcs', str2double(s.String)));
            lab('Swerling', 0.63);       obj.ui.swerling = mk('popupmenu', {'0', '1', '2', '3', '4'}, 0.59, ...
                @(s, ~) obj.setProperty('swerling', s.Value - 1));
            lab('Altitude (m)', 0.54);   obj.ui.alt = mk('edit', '', 0.50, @(s, ~) obj.setProperty('alt', str2double(s.String)));
            lab('Appears at (s)', 0.45); obj.ui.t_on = mk('edit', '', 0.41, @(s, ~) obj.setProperty('t_on', str2double(s.String)));
            mk('pushbutton', 'New target', 0.33, @(~, ~) obj.newTarget());
            mk('pushbutton', 'Undo point', 0.28, @(~, ~) obj.undoPoint());
            mk('pushbutton', 'Delete target', 0.23, @(~, ~) obj.deleteTarget());
            mk('pushbutton', 'Preview', 0.16, @(~, ~) viz.scenario(obj.scenario()));
            mk('pushbutton', 'Run', 0.11, @(~, ~) runScenario(obj.scenario()));
            mk('pushbutton', 'Save JSON...', 0.06, @(~, ~) obj.saveDialog());
            obj.syncPanel();
        end

        function syncPanel(obj)
            if isempty(obj.ui)
                return
            end
            t = obj.tgts(obj.cur);
            obj.ui.name.String = t.name;
            obj.ui.speed.String = num2str(t.speed);
            obj.ui.rcs.String = num2str(t.rcs);
            obj.ui.swerling.Value = t.swerling + 1;
            obj.ui.alt.String = num2str(t.alt);
            obj.ui.t_on.String = num2str(t.t_on);
        end

        function onClick(obj)
            if gca(obj.fig) ~= obj.ax
                return
            end
            cp = obj.ax.CurrentPoint(1, 1:2);
            if cp(1) < obj.ax.XLim(1) || cp(1) > obj.ax.XLim(2) || cp(2) < obj.ax.YLim(1) || cp(2) > obj.ax.YLim(2)
                return % click outside the map
            end
            cp = cp * 1e3;
            if strcmp(obj.fig.SelectionType, 'alt')
                obj.newTarget();
            else
                obj.addPoint(cp(1), cp(2));
            end
        end

        function saveDialog(obj)
            [f, d] = uiputfile('*.json', 'Save scenario', [obj.base.name '.json']);
            if ischar(f)
                obj.save(fullfile(d, f));
            end
        end

        function redraw(obj)
            delete(findobj(obj.ax, 'Tag', 'edit'));
            cols = lines(max(numel(obj.tgts), 1));
            for k = 1:numel(obj.tgts)
                t = obj.tgts(k);
                if isempty(t.pts)
                    continue
                end
                lw = 1.2 + 1.3*(k == obj.cur);
                P = t.pts / 1e3;
                plot(obj.ax, P(:,1), P(:,2), '-o', 'Color', cols(k,:), 'LineWidth', lw, ...
                    'MarkerFaceColor', cols(k,:), 'MarkerSize', 4, 'Tag', 'edit', 'HitTest', 'off');
                plot(obj.ax, P(1,1), P(1,2), 's', 'Color', cols(k,:), 'MarkerSize', 9, 'LineWidth', 1.5, ...
                    'Tag', 'edit', 'HitTest', 'off');
                dur = sum(hypot(diff(P(:,1)), diff(P(:,2)))) * 1e3 / t.speed;
                if size(P, 1) > 1
                    lbl = sprintf(' %s  %g m/s  %g m^2  (%.0f s)', t.name, t.speed, t.rcs, dur);
                else
                    lbl = sprintf(' %s  stationary  %g m^2', t.name, t.rcs);
                end
                if t.swerling > 0
                    lbl = sprintf('%s  SW%d', lbl, t.swerling);
                end
                text(obj.ax, P(1,1), P(1,2), lbl, 'Color', cols(k,:)*0.75, 'FontSize', 8, ...
                    'VerticalAlignment', 'bottom', 'Tag', 'edit', 'HitTest', 'off');
            end
            drawnow limitrate;
        end
    end
end
