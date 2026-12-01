function tests = test_scheduler
%TEST_SCHEDULER Search raster, dwell requests and the track revisit budget.
    tests = functiontests(localfunctions);
end

function setupOnce(~)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
end

function s = makeScheduler(varargin)
    p = config.set(config.defaults(), varargin{:});
    hw = config.derive(p);
    s = scheduler.Scheduler(p, hw, waveform.WaveformManager(p, hw));
end

function testRasterCoversSectorAndWraps(tc)
    s = makeScheduler('sched.search_sector', [-9 9], 'sched.beams_per_segment', 4);
    tc.verifyEqual(s.search_az, -9:3:9);
    seen = [s.nextSearchSegment(), s.nextSearchSegment()];
    tc.verifyEqual(seen, [-9 -6 -3 0 3 6 9 -9]);
end

function testDwellRequestFields(tc)
    s = makeScheduler();
    dw = s.makeDwell('track', 12.5, 3.2, 7);
    tc.verifyEqual(dw.type, 'track');
    tc.verifyEqual(dw.az, 12.5);
    tc.verifyEqual(dw.t0, 3.2);
    tc.verifyEqual(dw.mode, 'track');
    tc.verifyEqual(dw.track_id, 7);
    tc.verifyEqual(dw.duration, 32 / 5e3, 'RelTol', 1e-12);
    dw2 = s.makeDwell('search', 0, 4);
    tc.verifyEqual(dw2.id, dw.id + 1);
    tc.verifyTrue(isnan(dw2.track_id));
end

function testRevisitBudgetTakesStalestTracks(tc)
    s = makeScheduler('sched.max_track_dwells', 2);
    ids = s.selectRevisits([4 9 2 7], [0 0.8 0.1 0.5], [0.1 0.1 0.1 0.1]);
    tc.verifyEqual(ids, [9 7]);
    s = makeScheduler();
    tc.verifyEqual(s.selectRevisits([4 9 2 7], [0 0 0 0], [0 0 0 0]), [4 9 2 7]); % every frame by default
end

function testAdaptiveRevisitOnlyWhenDue(tc)
    s = makeScheduler('sched.revisit', 'adaptive', 'sched.revisit_sigma', 0.3, 'sched.max_revisit_interval', 1);
    % track 1 fresh and tight, 2 uncertain, 3 old, 4 fresh and tight
    ids = s.selectRevisits([1 2 3 4], [0.1 0.1 1.2 0.2], [0.05 0.5 0.05 0.1]);
    tc.verifyEqual(ids, [2 3]);
end

function testTrackAzimuthLimit(tc)
    s = makeScheduler('sched.max_track_az', 50);
    tc.verifyTrue(s.canPoint(-50));
    tc.verifyFalse(s.canPoint(50.1));
end
