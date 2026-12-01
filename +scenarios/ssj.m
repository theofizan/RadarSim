function scn = ssj()
%SSJ Baseline targets with a self screening spot noise jammer on T2.
%   40 dB J/N at 20 km covers the whole 5 MHz waveform band. T2 is hidden until it burns
%   through; the jam strobe still gives its bearing, which home-on-jam turns into an
%   angle-only track. The other targets are unaffected outside T2's beam.
scn = scenarios.baseline();
scn.name = 'ssj';
scn.description = 'Baseline + 40 dB self screening jammer on T2, with home-on-jam.';
scn.jammers = scene.jammer('type', 'SSJ', 'host', 'T2', 'jnr_dB', 40, 'Bj', 5e6);
scn.params.eccm.hoj = true;
end
