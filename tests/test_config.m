function tests = test_config
%TEST_CONFIG Parameter defaults, merging, dotted-path overrides and validation.
    tests = functiontests(localfunctions);
end

function setupOnce(~)
    addpath(fileparts(fileparts(mfilename('fullpath'))));
end

function testDefaultsValidate(~)
    config.validate(config.defaults());
end

function testUnknownFieldIsAnError(tc)
    p = config.defaults();
    tc.verifyError(@() config.set(p, 'proc.cfar.typ', 'OS'), 'config:unknownField');
    try
        config.set(p, 'proc.cfar.typ', 'OS');
    catch err
        tc.verifySubstring(err.message, 'Did you mean ''type''');
    end
end

function testSetNestedPath(tc)
    p = config.set(config.defaults(), 'proc.cfar.type', 'OS', 'env.sea_state', 4);
    tc.verifyEqual(p.proc.cfar.type, 'OS');
    tc.verifyEqual(p.env.sea_state, 4);
    tc.verifyEqual(p.proc.cfar.pfa, 1e-6); % untouched sibling
end

function testNewModesAllowed(tc)
    p = config.set(config.defaults(), 'waveform.modes.long', waveform.mode('tau', 40e-6, 'PRF', 3e3));
    tc.verifyTrue(isfield(p.waveform.modes, 'long'));
end

function testPrecedence(tc)
    % defaults < scenario params < name-value overrides
    scn = scenarios.baseline();
    scn.params.proc.cfar.type = 'GOCA';
    p = config.build(scn);
    tc.verifyEqual(p.proc.cfar.type, 'GOCA');
    p = config.build(scn, 'proc.cfar.type', 'SOCA');
    tc.verifyEqual(p.proc.cfar.type, 'SOCA');
end

function testValidationCatchesBadValues(tc)
    p = config.defaults();
    tc.verifyError(@() config.validate(config.set(p, 'proc.mti', 'four')), 'config:invalid');
    tc.verifyError(@() config.validate(config.set(p, 'env.sea_state', 9)), 'config:invalid');
    tc.verifyError(@() config.validate(config.set(p, 'waveform.assign.track', 'nope')), 'config:invalid');
    tc.verifyError(@() config.validate(config.set(p, 'waveform.modes.search.B', 20e6)), 'config:invalid');
end

function testSlcTurnsOnAuxChannel(tc)
    p = config.build('baseline', 'eccm.slc', true);
    tc.verifyTrue(p.radar.aux_channel);
end

function testLinkBudget(tc)
    % default link budget is set up for -5 dB single pulse SNR per sample, 1 m^2 at 20 km
    hw = config.derive(config.defaults());
    tc.verifyEqual(hw.snr_ref_dB, -5, 'AbsTol', 0.1);
    hw = config.derive(config.set(config.defaults(), 'radar.snr_override_dB', 3));
    tc.verifyEqual(hw.snr_ref_dB, 3, 'AbsTol', 1e-9);
end

function testAllScenariosBuild(tc)
    T = scenarios.list();
    for k = 1:height(T)
        [p, scn] = config.build(T.Name{k});
        tc.verifyTrue(isstruct(p) && isfield(scn, 'targets'), T.Name{k});
    end
end
