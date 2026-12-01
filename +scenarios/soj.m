function scn = soj()
%SOJ Stand-off jammer at 45 km on boresight, with sidelobe canceller and home-on-jam.
%   At 60 dB J/N the SOJ fills the sidelobes of every beam; the auxiliary channel cancels it
%   outside the mainlobe. Try runScenario('soj', 'eccm.slc', false) to see the difference.
scn = scenarios.baseline();
scn.name = 'soj';
scn.description = 'Baseline + 60 dB stand-off jammer at 45 km, 0 deg; sidelobe canceller and home-on-jam on.';
scn.jammers = scene.jammer('type', 'SOJ', 'pos', [0 45e3], 'jnr_dB', 60, 'Bj', 5e6);
scn.params.eccm.slc = true;
scn.params.eccm.hoj = true;
end
