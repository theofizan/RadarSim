%% What an imperfect receiver costs
% The sea clutter scenario through receivers with one impairment each. The signal processor
% is unchanged (it corrects nothing), so the differences are the price of each imperfection.
% Use it to set hardware requirements: ADC bits and headroom, I/Q balance, monopulse matching.
%
% What it shows with the defaults: the monopulse phase error is what costs (angle errors grow
% about 8x and with them the track error). A clipping ADC acts as a limiter: it caps clutter
% and noise spikes, so false alarms fall. Weak targets lose almost nothing at these clip
% levels: metrics.pdTest(10:4:18, 300, 'radar.adc_bits', 4, 'radar.adc_headroom_dB', 6)
% gives Pd within 0.01 of the ideal receiver, since 6 dB over the noise clips few samples. A DC offset lands in the zero Doppler bin: the MTI removes it,
% and without MTI it raises that bin's CFAR threshold like a crude clutter notch, which would
% also hide slow targets. I/Q imbalance at these levels leaves only a weak mirror image.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

base = {'sim.duration', 8, 'sim.live_plot', false, 'sim.make_plots', false, 'sim.verbose', false, ...
    'sim.clutter_diag', false};
cases = {
    'Ideal receiver',                 {}
    '12-bit ADC, 40 dB headroom',     {'radar.adc_bits', 12, 'radar.adc_headroom_dB', 40}
    '8-bit ADC, 20 dB headroom',      {'radar.adc_bits', 8, 'radar.adc_headroom_dB', 20}
    '4-bit ADC, 6 dB headroom',       {'radar.adc_bits', 4, 'radar.adc_headroom_dB', 6}
    'I/Q imbalance 1 dB / 5 deg',     {'radar.iq_gain_imbalance_dB', 1, 'radar.iq_phase_imbalance_deg', 5}
    'DC offset 20 dB (MTI removes it)', {'radar.dc_offset_dB', 20}
    'No MTI, ideal',                  {'proc.mti', 'none'}
    'No MTI, DC offset 20 dB',        {'proc.mti', 'none', 'radar.dc_offset_dB', 20}
    'Monopulse phase error 40 deg',   {'radar.mono_phase_error_deg', 40}
};
n = size(cases, 1);
[held, pd, fdet, ftrk, rms_pos] = deal(zeros(n, 1));
for i = 1:n
    rng(3);
    r = runScenario('sea_clutter', base{:}, cases{i,2}{:});
    held(i) = sum(r.coverage >= 90);
    pd(i) = mean(r.pd(r.pd_opp > 0));
    fdet(i) = r.false_dets_per_dwell;
    ftrk(i) = r.false_conf_tracks;
    good = ~r.scores.False;
    rms_pos(i) = sqrt(mean(r.scores.RMS_pos_err_m(good).^2));
    fprintf('%-30s done\n', cases{i,1});
end
T = table(cases(:,1), held, pd, fdet, ftrk, rms_pos, 'VariableNames', ...
    {'Receiver', 'TargetsHeld_of6', 'MeanSearchPd', 'FalseDetPerDwell', 'FalseTracks', 'RMSPosError_m'});
disp(T);
