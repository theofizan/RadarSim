function n = complexNoise(varargin)
%COMPLEXNOISE Unit-power circular complex Gaussian noise, same size arguments as randn.
    n = (randn(varargin{:}) + 1j*randn(varargin{:})) / sqrt(2);
end
