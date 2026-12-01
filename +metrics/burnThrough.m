function [R_bt, frac] = burnThrough(world, k, wf, rcs, snr_req_dB)
%BURNTHROUGH Self screening burn-through range against jammer k (m).
%   The signal-to-jamming ratio after pulse compression and Doppler integration reaches
%   snr_req_dB (default 13 dB). Echo power goes as 1/R^4 and the jamming as 1/R^2, so
%     S/J = snr_const rcs Gp (4 pi)^2 N0 / (erp G lambda^2 frac R^2)
%   with Gp the processing gain (pulse compression x pulses, Hamming losses) and frac the
%   fraction of the waveform's energy inside the spot band (only that part is jammed).
%
%   Ref: [Schleher99] ch. 5 (docs/references.md)
    if nargin < 5
        snr_req_dB = 13;
    end
    hw = world.hw;
    j = world.jammers(k);
    N = wf.num_samples;
    TX = abs(fft(wf.tx, N)).^2;
    f = (0:N-1) * hw.fs / N;
    f(f >= hw.fs/2) = f(f >= hw.fs/2) - hw.fs;
    frac = sum(TX(abs(f - j.fj) <= j.Bj/2)) / sum(TX);
    w = util.hammingWindow(wf.M);
    Gp = wf.pc_gain * sum(w)^2 / sum(w.^2);
    jr = j.erp * hw.G * hw.lambda^2 / ((4*pi)^2 * hw.N0) * frac; % J/N density x R^2
    R_bt = sqrt(hw.snr_const * rcs * Gp / (jr * util.undb(snr_req_dB)));
end
