function X = receiverImpairments(X, hw, is_difference)
%RECEIVERIMPAIRMENTS Analog receiver and ADC imperfections applied to one channel.
%   X = scene.receiverImpairments(X, hw, is_difference)
%   In order, as in a real receiver:
%     monopulse mismatch  difference channel only: gain hw.mono_gain and phase hw.mono_phase
%                         relative to the sum channel (biases and scales the monopulse angle)
%     I/Q imbalance       Q branch gain (1 + e) and quadrature phase error phi:
%                         Q' = (1 + e) (Q cos(phi) + I sin(phi)); image rejection ~ 4 / (e^2 + phi^2)
%     DC offset           constant complex offset hw.dc (amplitude, noise rms = 1)
%     ADC                 hw.adc_bits per I and Q over +/- hw.adc_fs (clips beyond full scale)
%   All are off with the defaults (radar.adc_bits = [], zero errors). The signal processor
%   does not correct any of them, so their effect shows up directly in the results.
%
%   Ref: [Richards14] ch. 3 (docs/references.md)
    if nargin < 3
        is_difference = false;
    end
    if is_difference && (hw.mono_gain ~= 1 || hw.mono_phase ~= 0)
        X = X * (hw.mono_gain * exp(1j*hw.mono_phase));
    end
    if hw.iq_gain ~= 1 || hw.iq_phase ~= 0
        I = real(X);
        Q = imag(X);
        X = complex(I, hw.iq_gain * (Q*cos(hw.iq_phase) + I*sin(hw.iq_phase)));
    end
    if hw.dc ~= 0
        X = X + hw.dc;
    end
    if ~isempty(hw.adc_bits)
        step = 2*hw.adc_fs / 2^hw.adc_bits;
        q = @(v) min(max(round(v / step) * step, -hw.adc_fs), hw.adc_fs - step);
        X = complex(q(real(X)), q(imag(X)));
    end
end
