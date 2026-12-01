# Roadmap

These are possible next steps, grouped by what they bring. They come roughly in order of value for turning the simulator into a working radar. None is required to use what is here.

## Toward a working radar

Where things stand:
- The target radar is chosen and sized: [campus_radar.md](campus_radar.md).
- The radar side runs in C++ and matches MATLAB block by block: [cpp_port.md](cpp_port.md).
- The field tests are written: [field_validation.md](field_validation.md).

Next, in order:

1. **Spectrum.** 1 W into a 20 dBi array needs an experimental license (or a much lower EIRP). Start this first; it takes the longest.
2. **Radio driver.** Fill in `SdrFrontEnd` (`cpp/include/radarsim/frontend.hpp`) for the chosen radio: UHD for a USRP B210, libiio for Pluto or other AD936x boards. Pass tests 0 and 1 (bring-up and loopback) with it.
3. **Positioner.** Stepping 12.7° and settling within the 18 ms the dwell slot allows needs a fast servo stage, or a switched-beam (Butler matrix) array. Set `sched.dwell_slot` to what the hardware achieves and re-run `scenarios.campus`.
4. **Real time on the target.** Swap in FFTW or NEON FFTs, run the two channels on two cores, and use running sums in the CFAR. Then measure with `radarsim_replay` against the 100 ms slot.
5. **Calibrate.** Run the corner reflector test (test 2) for the monopulse slope, the boresight bearing and the absolute sensitivity. The impairment study (`examples/receiver_impairments.m`) shows that the Σ/Δ phase match matters most.
6. **Measure the environment** (test 4). Put the measured leakage and clutter into `radar.leakage_dB` and `env.ground`, predict test 5 in simulation, then run it.
7. **Leakage headroom.** If the ADC's dynamic range is the limit (section 3 of campus_radar.md), add isolation or analog leakage cancellation before buying a better radio.

## Radar capability

- **Ambiguity resolution.** Staggered PRFs already fill MTI blind speeds (`'PRF', [5e3 5.6e3]`). Next, combine detections from different PRFs (Chinese remainder or clustering) to resolve Doppler and range ambiguity. Fast targets would then get a correct initial velocity without `track.doppler_init = false`.
- **Elevation.** Add a 3-D geometry, an elevation beam and height finding. Multipath already uses target altitude.
- **Association.** Replace nearest neighbor with global nearest neighbor (Hungarian / auction) or JPDA for dense raids and crossings.
- **Track initiation.** Add M-of-N logic with velocity consistency, and track quality scores driving the adaptive revisits.
- **Clutter.** Add clutter maps (cell-by-cell average power for slow and stationary targets), adaptive MTI weights, terrain masking and multipath for the land clutter, and rain.
- **Classification.** Use micro-Doppler (drone rotors, a walker's limbs) to tell drones, people and birds apart; the 0.32 m/s Doppler bins of the campus radar resolve it.
- **ECCM.** Add deception jamming (range/velocity gate pull-off) and a jammer that follows frequency hops.
- **Waveforms.** Add NLFM (low sidelobes without a taper), Costas codes and pulse-to-pulse waveform diversity.

## Software

- A MATLAB project (`.prj`).
- Unit tests for the sweep examples, run at a reduced size.
- SigMF alongside `.npy` for recordings, to share them with other SDR tools.
- Port the remaining blocks to C++ if the radar needs them: staggered PRF cycling, frequency agility, the sidelobe canceler, home-on-jam.
