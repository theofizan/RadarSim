function X = rangeDoppler(x, wf, mti) %#codegen
%RANGEDOPPLER Pulse compression, optional MTI, Hamming-windowed Doppler FFT.
%   X = sigproc.rangeDoppler(x, wf, mti) takes pulses x range samples and returns
%   range x Doppler (fftshifted, zero padded back to wf.M bins so it lines up with wf.vel).
%
%   Ref: [Richards14] ch. 5 (docs/references.md)
    y = sigproc.pulseCompress(x, wf);
    y = sigproc.mtiFilter(y, mti);
    w = util.hammingWindow(size(y, 1));
    X = fftshift(fft(y .* w, wf.M, 1), 1).';
end
