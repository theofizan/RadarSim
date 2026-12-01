# Roadmap

These are possible next steps, grouped by what they bring. They come roughly in order of value for turning the simulator into a working radar. None is required to use what is here.

## Toward a working radar

1. **Pick the hardware and write its front end.** The usual choices are an SDR with two coherent receive channels (sum and difference), or a single channel plus a mechanically scanned antenna (set `radar.km` and use beam-splitting instead of monopulse). Implement `transmitReceive` / `noiseOnly` as in `+frontend/HardwareTemplate.m`.
2. **Cabled loopback, then record and replay.** Validate range zero, noise normalization and the waveform through a delay line. Record cubes and process them offline with `frontend.Replay`. See [hardware.md](hardware.md).
3. **Calibrate the monopulse.** The impairment study (`examples/receiver_impairments.m`) shows that the Σ/Δ phase match matters more than the other front-end errors. Plan a calibration and a check for it.
4. **Real-time processing.** Profile on the target. Use `tools/build_mex('lib')` C sources as the starting point, link an optimized FFT, and move pulse compression, the Doppler FFT and CFAR to an FPGA or GPU if needed.
5. **A timing-accurate scheduler.** Add the real dead time between dwells (beam steering, LO settling, processing latency) to the dwell duration, and check that the frame layout still holds.

## Radar capability

- **Ambiguity resolution.** Staggered PRFs already fill MTI blind speeds (`'PRF', [5e3 5.6e3]`). Next, combine detections from different PRFs (Chinese remainder or clustering) to resolve Doppler and range ambiguity. Fast targets would then get a correct initial velocity without `track.doppler_init = false`.
- **Elevation.** Add a 3-D geometry, an elevation beam and height finding. Multipath already uses target altitude.
- **Association.** Replace nearest neighbor with global nearest neighbor (Hungarian / auction) or JPDA for dense raids and crossings.
- **Track initiation.** Add M-of-N logic with velocity consistency, and track quality scores driving the adaptive revisits.
- **Clutter.** Add clutter maps (cell-by-cell average power for slow and stationary targets), adaptive MTI weights, land clutter, and rain.
- **ECCM.** Add deception jamming (range/velocity gate pull-off) and a jammer that follows frequency hops.
- **Waveforms.** Add NLFM (low sidelobes without a taper), Costas codes and pulse-to-pulse waveform diversity.

## Software

- A MATLAB project (`.prj`) and a packaged toolbox (`.mltbx`) for one-click install.
- Unit tests for the sweep examples, run at a reduced size.
- A Python front end or a recorded-data reader for a common SDR file format, to share recordings with other tools.
