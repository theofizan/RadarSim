# Changelog

## Unreleased

This release aims RadarSim at the radar it will become: a short-range campus radar on a software-defined radio, with a C++ port of the radar side and a plan for validating it in the field.

**Campus SDR radar**
- `config.preset('campus_sdr')` and `scenarios.campus`. The radar is 5.8 GHz, 20 MS/s, 12-bit ADC, two coherent receive channels and 1 W, with full duplex at -60 dB isolation and 8-element patch arrays. The scene has drones, walkers, a cyclist and a car. `docs/campus_radar.md` derives the design from the radio's limits and flags the open items: regulatory EIRP and the positioner's speed.
- Ground clutter (`scene.ground`): constant gamma with a Gaussian Doppler spread, plus bright stationary discretes.
- Direct transmit-to-receive leakage with pulse-to-pulse phase jitter. `radar.blanking = false` gives a full-duplex receiver.
- Zero-Doppler canceler (`proc.mti = 'mean'`).
- Receive range gate (`waveform.mode` `rx_window`), so the unambiguous range `R_amb` is kept separate from the recorded range `R_max`.
- Track while scan (`sched.revisit = 'none'`).
- Fixed dwell clock (`sched.dwell_slot`): every dwell takes max(CPI, slot), 10 Hz on the campus radar.
- Scoring tolerances are now parameters (`sim.score`). A fast echo path covers dwells whose range walk is negligible.
- `examples/campus_design.m` plots the link budget, the ADC's dynamic range, and the range and Doppler responses.

**Antenna and display**
- Antenna pattern models (`+antenna`): Gaussian, tapered aperture, linear array with electronic or mechanical scan, and measured table. Each has a per-scan monopulse calibration. `viz.AntennaExplorer` shows patterns, footprints and calibration.
- Fast run display and MP4 video at 10 Hz (`sim.video`). A frame that spans several ticks is replayed dwell by dwell, with the running beam highlighted.

**C++ port** (`cpp/`, `docs/cpp_port.md`)
- Ported to C++17: waveform design (LFM, P4, Barker13), the full signal processor (int16 IQ through to detections), beam merge, CV and IMM tracking with track while scan, the scheduler and the controller loop. A documented `SdrFrontEnd` skeleton lays out the radio driver.
- `tools/export_golden.m` writes golden vectors for every block from the MATLAB code. A CMake/GoogleTest suite (26 tests) checks the C++ against them, in double and single precision.
- `radarsim_replay` times each block against the 100 ms slot. One dwell takes 20 ms in float on one desktop core.
- Block diagram, interface control table and the 10 Hz frame timeline.

**Field validation** (`docs/field_validation.md`)
- A test plan with pass/fail numbers: bring-up, RF loopback, corner reflector, empty-scene false alarms, clutter and leakage characterization, and GPS-logged movers.
- Tools for field data:
  - `config.toText` / `config.fromText`: one configuration file shared by the simulation and the radio
  - `util.writeNpy` / `util.readNpy`
  - `frontend.loadRecording`: radio recordings into `frontend.Replay`
  - `scene.gpsTarget`: GPS logs as truth targets
  - `metrics.falseAlarmRate`

**Validation**
- `tests/test_crosscheck.m` checks our blocks against MathWorks implementations: `radareqsnr`, `phased.LinearFMWaveform`, `phased.MatchedFilter`, `ambgfun`, `phased.CFARDetector2D`, `shnidman` and `trackingKF`. Each check is skipped when its toolbox is missing.
- 87 MATLAB tests. CI also builds and tests the C++ port.

**Fixes**
- The Doppler axis (`wf.vel`) was half a bin off for odd pulse counts; it now follows `fftshift`.
- PPI labels are offset in proportion to the display range, which matters for short-range radars.
- `metrics.performance` prints small RCS values and the dwell rate.
- American spelling throughout.

## 0.1.0 (2026-12-01)

This is the first public version. The single-file `radar_sim.m` (kept in `legacy/`) has been split into packages that follow the structure of a real radar.

**Architecture**
- The scene generator / RF front end (`+scene`) is separate from the radar computer (`RadarController`). They communicate only through dwell requests and IQ cubes.
- The radar computer is made up of the scheduler (`+scheduler`), waveform mode manager (`+waveform`), signal processor (`+sigproc`) and track manager (`+tracker`).
- Record/replay front ends and a hardware skeleton (`+frontend`) are included. Replaying a recording reproduces a run exactly.

**Configuration and scenarios**
- One documented defaults file, with typo-checked overrides by dotted path. `docs/parameters.md` is generated from it.
- `tools/package_toolbox.m` builds an installable `.mltbx`.
- Nine scenarios plus a template. Geometry can be given in x/y or range/azimuth, as waypoints or paths. JSON scenario files are supported.
- The link budget (Pt, G, NF, losses) sets the SNR, and jammer power is given as ERP or J/N.

**Radar features beyond the original**
- Waveform modes per dwell type, each with its own pulse, PRF and pulse count. Staggered PRF modes fill MTI blind speeds.
- Range-only CFAR windows (robust on narrow clutter ridges).
- IMM tracker, adaptive track revisits and a per-frame track dwell budget.
- Second-time-around (range-folded) target echoes, and several jammers at once.
- Receiver impairments: ADC quantization and clipping, I/Q imbalance, DC offset, monopulse mismatch.
- The signal processor's numeric core compiles to C with MATLAB Coder (`tools/build_mex.m`), and the compiled code is verified identical.
- Live operator console, point-and-click scenario editor, radar timeline, performance calculator, Pd vs SNR and Pfa tests.

**Validation**
- Reproduces the original simulator's jamming and sea-state sweeps.
- Pd matches CA-CFAR theory, and clutter power, echo SNR and J/N match their models.
- 64 tests (`runTests`), including Code Analyzer cleanliness, also run in GitHub Actions.
