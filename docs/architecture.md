# Architecture

The simulator is split along the same lines as a real radar. A **front end** turns a dwell request into raw IQ. In simulation that is `scene.Scene`; in hardware it would be the exciter, antenna, receiver and ADC. The **radar computer** (`RadarController`) does everything else, using only that IQ. Truth never crosses this boundary. It is used by `runScenario` and the `+metrics` package, and only to score the radar afterwards.

```mermaid
flowchart LR
    subgraph World["Front end (simulation: +scene)"]
        SC["scene.Scene<br/>targets · sea clutter · jammers<br/>antenna · receiver noise"]
    end
    subgraph Radar["Radar computer (RadarController)"]
        SCH["scheduler.Scheduler<br/>search raster · revisits (frame / adaptive) · HOJ"]
        WFM["waveform.WaveformManager<br/>modes · matched filters · agility"]
        SP["sigproc.SignalProcessor<br/>PC · MTI · Doppler · CFAR<br/>blanking · monopulse · SLC"]
        TM["tracker.TrackManager<br/>CV Kalman or IMM · gating · M-of-N<br/>+ tracker.AngleTracker (HOJ)"]
    end
    CFG["config.defaults<br/>+ scenario params<br/>+ overrides"] --> Radar
    CFG --> World
    SCH -- "dwell request" --> WFM
    WFM -- "dwell + waveform" --> SC
    SC -- "IQ cube (sum, Δ, aux)" --> SP
    SP -- "detections" --> TM
    TM -- "predicted tracks" --> SCH
    SC -. "truth (scoring only)" .-> MET["+metrics / +viz"]
    TM -. "tracks" .-> MET
```

## One frame

`RadarController.runFrame` runs one scheduling frame:

1. **Search segment.** `sched.nextSearchSegment()` returns the next `beams_per_segment` beam positions of the raster. Each beam is a dwell: request → front end → processor. Detections from the segment are merged across neighboring beams (`sigproc.mergeBeams`) and passed to `tm.searchUpdate`, which updates tentative tracks or starts new ones.
2. **Track revisits.** Each confirmed track is predicted to the current time. With `sched.revisit = 'frame'` every track gets a dwell at its predicted azimuth. With `'adaptive'`, only tracks whose predicted cross-range uncertainty exceeds `revisit_sigma` beamwidths, or that are older than `max_revisit_interval`, get one. Dwells use the track waveform mode. A track outside `max_track_az` takes a miss instead. If more revisits are due than `sched.max_track_dwells`, the ones updated longest ago go first.
3. **Home-on-jam** (if enabled). The segment's jam strobes update an angle-only track on the jammer, and the jammer gets a dwell at the predicted bearing.
4. **Prune.** Tracks with too many misses are deleted.

Time advances by each dwell's duration (`pulses / PRF`). There is no dead time between dwells.

## Interfaces

These structs are the contracts between modules. Anything that produces or consumes them can be swapped in.

### Dwell request (`scheduler.Scheduler.makeDwell`)

| Field | Meaning |
|---|---|
| `id` | running dwell number |
| `type` | `'search'`, `'track'`, `'hoj'` or `'cal'` |
| `az` | beam azimuth (deg) |
| `t0` | time of the first pulse (s) |
| `mode` | waveform mode name (key into the `WaveformManager`) |
| `freq_offset` | carrier offset for this dwell (Hz), used for frequency agility |
| `track_id` | track being revisited, `NaN` otherwise |
| `duration` | time the dwell occupies (s): the CPI `wf.duration`, or `sched.dwell_slot` if longer (fixed dwell clock) |

### Waveform (`waveform.design`)

A designed mode carries what both sides need: the transmit samples `tx`, the matched filter `ref`/`H`, PRF/PRI, pulses `M`, samples per PRI, the velocity axis `vel`, `R_max`, `R_blind`, the peak sidelobe `psl`, and the CFAR reference spacing `cfar_step`. The front end also uses `eval(t)` (the analytic pulse) to place echoes at fractional sample delays.

### IQ cube (front end → processor)

| Field | Meaning |
|---|---|
| `sum` | `M × N` complex samples, pulses × range samples, unit-power receiver noise per sample |
| `del` | azimuth difference channel, same size |
| `aux` | auxiliary omni channel when `radar.aux_channel` is on, else `[]` |
| `dwell` | the request this answers |

Samples during transmit are zero (receiver blanked).

### Detection (`sigproc.emptyDetections`)

`R` (m, interpolated), `vel` (closing m/s), `snr` (over the CFAR noise estimate), `az` (monopulse, deg), `t`, `rbin`, `dbin`, `beam_az`, `dwell_id`.

### Track (`tracker.TrackManager`)

`id`, `x = [x vx y vy]`, `P`, `t`, `hits`, `misses`, `confirmed`, `t_confirmed`, `imm` (per-model states and mode probabilities when `track.filter = 'imm'`), `hist` (one row `[t x vx y vy confirmed p_maneuver]` per update).

## Running on hardware or recorded data

`RadarController` calls only two methods on its front end:

```matlab
cube = fe.transmitReceive(dwell, wf)   % transmit the dwell, return the IQ cube
cube = fe.noiseOnly(dwell, wf)         % receiver noise, transmitter off (noise calibration)
```

Any object with these two methods can drive the radar ([hardware.md](hardware.md) has the details). `frontend.Recorder` wraps a front end and keeps every cube it returns. `frontend.Replay` serves recorded cubes back in order. `examples/record_and_replay.m` records a simulated run, replays it into a fresh controller and checks that the tracks are identical. A hardware driver would implement the same two methods: set up the exciter from `wf.tx`, `dwell.freq_offset` and `dwell.az`, then return the digitized channels in cube format.

The C++ port ([cpp_port.md](cpp_port.md)) keeps the same boundary: `radarsim::FrontEnd` has the same two methods, and `ReplayFrontEnd` and the `SdrFrontEnd` skeleton implement it. Cubes the radio records (`.npy`) come back into MATLAB with `frontend.loadRecording`, so field data runs through this reference implementation unchanged.

## Packages

| Package | Role | Main entry points |
|---|---|---|
| `+config` | parameter defaults, merging, validation, derived hardware | `defaults`, `build`, `set`, `derive`, `validate` |
| `+scenarios` | scenario definitions (geometry, threats, parameter overrides) | `list`, `load`, one file per scenario, `template`, `fromFile` / `toFile` (JSON) |
| `+scene` | truth + RF front end: targets, sea clutter (`+sea`), jammers, antenna, receiver | `Scene`, `target`, `jammer` |
| `+waveform` | pulse generation, waveform design, mode manager | `mode`, `design`, `WaveformManager`, `export` |
| `+sigproc` | the IQ signal processor | `SignalProcessor`, `rangeDoppler`, `cfar2d`, `cfarAlpha` |
| `+tracker` | track manager and filters | `TrackManager`, `AngleTracker`, `kfPredict`/`kfUpdate`, `immPredict`/`immUpdate` |
| `+scheduler` | radar resource manager | `Scheduler` |
| `+frontend` | front end adapters (record / replay, hardware skeleton) | `Recorder`, `Replay`, `HardwareTemplate` |
| `+metrics` | scoring against truth, diagnostics, design numbers | `scoreDwell`, `trackScores`, `coverage`, `pfaTest`, `pdTest`, `clutterStats`, `performance` |
| `+viz` | figures and the live console | `Console`, `ppi`, `scenario`, `timeline`, `waveforms`, `rangeDoppler`, `clutterDiagnostics` |
| `+util` | small helpers (coordinates, dB, windows, constants) | |

## Modeling assumptions and limits

- 2-D geometry: the radar is at the origin and targets move in the horizontal plane. Altitude is used only for sea multipath.
- Antenna: Gaussian mainlobe with a flat sidelobe floor and amplitude comparison monopulse in azimuth only. Targets in the sidelobes are not injected (−60 dB two way at the default −30 dB one-way level).
- Targets beyond the unambiguous range fold in as second-time-around echoes (missing from the first pulses of each dwell, since there is no transmission before it). Doppler can alias; `scoreDwell` accounts for both when scoring.
- Sea clutter: one scatterer per range sample, sidelobe clutter ignored, texture fixed over a dwell (see `docs/references.md`).
- Jammers: spot noise, one way. The receive-side system loss is not applied to the jamming.
- The scheduler uses a fixed frame layout (search segment, then revisits) rather than a general priority queue. Revisits are every frame or adaptive. Time is the sum of the dwell lengths.
