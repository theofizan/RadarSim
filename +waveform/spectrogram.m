function [S, f_axis, t_axis] = spectrogram(s, fs, win_len, hop, nfft)
%SPECTROGRAM Short-time Fourier transform with a Hamming window (no toolbox needed).
%   [S, f, t] = waveform.spectrogram(s, fs, win_len, hop, nfft), S is nfft x frames, fftshifted.
    s = s(:).';
    x = [zeros(1, win_len) s zeros(1, win_len)];
    w = util.hammingWindow(win_len).';
    starts = 1:hop:numel(x)-win_len+1;
    S = zeros(nfft, numel(starts));
    for i = 1:numel(starts)
        S(:,i) = fftshift(fft(x(starts(i):starts(i)+win_len-1) .* w, nfft));
    end
    f_axis = (-nfft/2:nfft/2-1) * fs / nfft;
    t_axis = (starts - 1 + win_len/2 - win_len) / fs;
end
