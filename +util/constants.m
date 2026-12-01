function c = constants()
%CONSTANTS Physical constants used across the simulator.
    c.c = 299792458;        % speed of light (m/s)
    c.k = 1.380649e-23;     % Boltzmann (J/K)
    c.T0 = 290;             % reference noise temperature (K)
    c.ae = 4/3 * 6371e3;    % effective (4/3) earth radius (m)
    c.g = 9.81;             % gravity (m/s^2)
end
