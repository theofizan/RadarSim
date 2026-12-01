function y = pulseCompress(x, wf) %#codegen
%PULSECOMPRESS Matched filter each pulse (rows of x) by fast convolution with wf.ref.
%   Output sample n lines up with an echo whose leading edge is at sample n (range bin n-1).
%
%   Ref: [Richards14] ch. 4 (docs/references.md)
    y = ifft(fft(x, wf.Nfft, 2) .* wf.H, [], 2);
    y = y(:, 1:size(x, 2));
end
