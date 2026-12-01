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

function testImmFollowsManoeuvre(tc)
    % 250 m/s target flying straight for 4 s, then a 6 g turn: the low-q CV filter loses it
    % (gate misses), the IMM switches to its manoeuvre model and keeps every update
    rng(8);
    dt = 0.1;
    t = 0:dt:12;
    v = 250; w = 6*9.81/v; % turn rate (rad/s)
    hdg = pi + (t > 4) .* (t - 4) * w;          % heading measured from +x, starts flying -x
    vel = v * [cos(hdg); sin(hdg)];
    pos = [0; 15e3] + cumsum([[0; 0], vel(:,1:end-1) * dt], 2);
    misses = struct();
    for filt = {'cv', 'imm'}
        p = config.set(tc.TestData.p, 'track.filter', filt{1}, 'track.q', 3, 'track.init_vel_sigma', 300);
        tm = tracker.TrackManager(p, tc.TestData.hw);
        for k = 1:3 % confirm with the first three points
            [R, az] = util.xy2polar(pos(:,k));
            tm.searchUpdate(det(R, az, 0, 1e4, t(k)), az);
        end
        id = tm.confirmedIds();
        n_miss = 0;
        for k = 4:numel(t)
            [R, az] = util.xy2polar(pos(:,k) + 5*randn(2, 1));
            if isempty(tm.confirmedIds()), break; end
            n_miss = n_miss + ~tm.trackDwellUpdate(id, det(R, az, 0, 1e4, t(k)));
        end
        misses.(filt{1}) = n_miss;
        if strcmp(filt{1}, 'imm')
            h = tm.tracks(1).hist;
            p_straight = mean(h(h(:,1) > 2 & h(:,1) < 3.9, 7));
            p_turn = max(h(h(:,1) > 4 & h(:,1) < 8, 7));
            tc.verifyLessThan(p_straight, 0.2);             % quiet model on the straight leg
            tc.verifyGreaterThan(p_turn, 3*p_straight);     % manoeuvre model takes over in the turn
        end
    end
    tc.verifyEqual(misses.imm, 0);
    tc.verifyGreaterThan(misses.cv, 0);
end

function testAngleTrackerFollowsAndDropsJammer(tc)
    p = tc.TestData.p;
    hoj = tracker.AngleTracker(p);
    az = -45:3:45;
    % quiet scan: no strobe, no track
    scan = [zeros(numel(az), 1), az', zeros(numel(az), 1), az'];
    hoj.searchUpdate(scan(1:8,:), scan);
    tc.verifyFalse(hoj.active());
    % a jammer at 10 deg drifting at 0.5 deg/s raises the beams around it
    for t = 0:0.5:5
        jaz = 10 + 0.5*t;
        rise = 30 * exp(-4*log(2)*((az - jaz)/3).^2)';
        scan = [t*ones(numel(az), 1), az', rise, jaz*ones(numel(az), 1)];
        hoj.searchUpdate(scan, scan);
        a = hoj.predictAz(t + 0.1);
        hoj.dwellUpdate(t + 0.1, 30, jaz + 0.05, 3);
    end
    tc.verifyTrue(hoj.active());
    tc.verifyEqual(a, 10 + 0.5*5.1, 'AbsTol', 0.5);
    tc.verifyEqual(hoj.x(2), 0.5, 'AbsTol', 0.2); % bearing rate
    % jammer switches off: the angle track is dropped after hoj_max_miss dwells
    for k = 1:p.eccm.hoj_max_miss
        hoj.dwellUpdate(6 + k*0.1, 0, 0, 3);
    end
    tc.verifyFalse(hoj.active());
end

function d = det(R, az, vel, snr, t)
    d = sigproc.emptyDetections();
    d(1).R = R; d(1).az = az; d(1).vel = vel; d(1).snr = snr; d(1).t = t;
end
