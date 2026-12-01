function [z, Rm] = polarMeasurement(R, az, sigma_R, sigma_az)
%POLARMEASUREMENT Range/azimuth measurement converted to [x; y] with its covariance.
%   sigma_R in m, az and sigma_az in degrees. Linearized conversion.
%
%   Ref: [BarShalom01] sec. 10.4 (docs/references.md)
    z = [R*sind(az); R*cosd(az)];
    J = [sind(az) R*cosd(az); cosd(az) -R*sind(az)];
    Rm = J * diag([sigma_R^2, (sigma_az*pi/180)^2]) * J';
end
