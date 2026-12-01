%% Regenerate the figures used in README.md (docs/img)
close all;
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
out = fullfile(root, 'docs', 'img');
if ~exist(out, 'dir'), mkdir(out); end
quiet = {'sim.live_plot', false, 'sim.verbose', false};
save_fig = @(f, name) exportgraphics(f, fullfile(out, [name '.png']), 'Resolution', 100);

% scenario geometry previews
save_fig(viz.scenario('crossing'), 'scenario_crossing');
save_fig(viz.scenario('maneuver'), 'scenario_maneuver');

% waveform comparison
save_fig(viz.waveforms(), 'waveforms');

% runs: PPI (first figure), range-Doppler (second)
runs = {'baseline', 'sea_clutter', 'ssj', 'maneuver', 'raid', 'campus'};
for k = 1:numel(runs)
    close all;
    res = runScenario(runs{k}, quiet{:});
    if strcmp(runs{k}, 'ssj')
        viz.timeline(res, [0 6]);
    end
    figs = findobj('Type', 'figure');
    for f = figs'
        nm = f.Name;
        if startsWith(nm, 'PPI')
            save_fig(f, ['ppi_' runs{k}]);
        elseif strcmp(nm, 'Range-Doppler') && strcmp(runs{k}, 'baseline')
            save_fig(f, 'range_doppler');
        elseif strcmp(nm, 'Sea Clutter')
            save_fig(f, 'sea_clutter_diag');
        elseif strcmp(nm, 'Timeline')
            save_fig(f, 'timeline_ssj');
        elseif strcmp(nm, 'Track Errors') && strcmp(runs{k}, 'maneuver')
            save_fig(f, 'track_errors_maneuver');
        end
    end
end
close all;

% campus radar: design panels and one frame of the 10 Hz run video
save_png = true;   % read by campus_design
run(fullfile(root, 'examples', 'campus_design.m'));
close all;
vid = [tempname '.mp4'];
runScenario('campus', quiet{:}, 'sim.make_plots', false, 'sim.video', vid, 'sim.duration', 12);
v = VideoReader(vid);
v.CurrentTime = 11;
imwrite(readFrame(v), fullfile(out, 'video_campus.png'));
clear v;
delete(vid);
close all;
fprintf('Figures written to %s\n', out);
