function tests = test_tracker
%TEST_TRACKER Kalman filter consistency and track manager life cycle.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
    p = config.defaults();
    tc.TestData.p = p;
    tc.TestData.hw = config.derive(p);
end

function testKalmanConvergesOnStraightLine(tc)
    rng(11);
    v = [80; -60];
    sig = 20;
    trk = struct('x', [0; 0; 0; 0], 'P', diag([sig^2 200^2 sig^2 200^2]), 't', 0);
    for t = 0.5:0.5:30
        z = v*t + sig*randn(2, 1);
        trk = tracker.kfUpdate(tracker.kfPredict(trk, t, 1), z, sig^2*eye(2));
    end
    tc.verifyEqual(trk.x([2 4]), v, 'AbsTol', 3);
    tc.verifyEqual(trk.x([1 3]), v*30, 'AbsTol', 3*sig);
    tc.verifyEqual(trk.P, trk.P', 'AbsTol', 1e-9); % Joseph form keeps it symmetric
end

function testGateDistanceIsChiSquare(tc)
    rng(2);
    trk = struct('x', [0; 0; 0; 0], 'P', diag([100 1 100 1]), 't', 0);
    Rm = 25*eye(2);
    d2 = zeros(1, 4000);
    for i = 1:numel(d2)
        z = sqrt(125)*randn(2, 1);
        d2(i) = tracker.gateDistance(trk, z, Rm);
    end
    tc.verifyEqual(mean(d2), 2, 'AbsTol', 0.15); % chi-square, 2 dof
end

function testConfirmAfterHits(tc)
    tm = tracker.TrackManager(tc.TestData.p, tc.TestData.hw);
    for k = 1:3
        d = det(15e3 - 50*k*0.3, 2, 50, 1000, k*0.3);
        tm.searchUpdate(d, 2);
        if k < 3
            tc.verifyEmpty(tm.confirmedIds());
        end
    end
    tc.verifyEqual(numel(tm.confirmedIds()), 1);
end

function testTentativeTrackDropsAfterMisses(tc)
    tm = tracker.TrackManager(tc.TestData.p, tc.TestData.hw);
    tm.searchUpdate(det(15e3, 2, 0, 1000, 0), 2);
    tc.verifyEqual(numel(tm.tracks), 1);
    tm.searchUpdate(sigproc.emptyDetections(), 2); % beam covered, nothing found
    tm.searchUpdate(sigproc.emptyDetections(), 2);
    tm.prune();
    tc.verifyEmpty(tm.tracks);
    tc.verifyEqual(numel(tm.dead), 1);
end

function testTrackDwellMaintainsTrack(tc)
    tm = tracker.TrackManager(tc.TestData.p, tc.TestData.hw);
    for k = 1:3
        tm.searchUpdate(det(15e3 - 50*k*0.3, 2, 50, 1000, k*0.3), 2);
    end
    id = tm.confirmedIds();
    [~, az, R] = tm.predict(id, 1.2);
    tc.verifyEqual(az, 2, 'AbsTol', 0.1);
    tc.verifyEqual(R, 15e3 - 50*1.2, 'AbsTol', 30);
    hit = tm.trackDwellUpdate(id, det(15e3 - 50*1.2, 2, 50, 1000, 1.2));
    tc.verifyTrue(hit);
    hit = tm.trackDwellUpdate(id, det(9e3, -20, 0, 1000, 1.4)); % far outside the gate
    tc.verifyFalse(hit);
end

function d = det(R, az, vel, snr, t)
    d = sigproc.emptyDetections();
    d(1).R = R; d(1).az = az; d(1).vel = vel; d(1).snr = snr; d(1).t = t;
end
