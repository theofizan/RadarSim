# Changelog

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
