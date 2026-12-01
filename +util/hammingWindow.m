function w = hammingWindow(N) %#codegen
%HAMMINGWINDOW N-point Hamming window as a column (no toolbox needed).
    if N == 1
        w = 1;
        return
    end
    w = 0.54 - 0.46*cos(2*pi*(0:N-1)'/(N-1));
end
