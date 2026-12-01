# RadarSim

A modular pulse-Doppler **search-and-track radar** simulator in MATLAB. The radar scans a sector, detects targets in raw IQ data, starts tracks on what it finds, and revisits each confirmed track with its own track dwells. The environment includes K-distributed sea clutter, noise jammers and fluctuating targets.

The code mirrors how a real radar is built. A **scene generator** produces the IQ a receiver would digitize. A **radar controller** turns that IQ into tracks without access to the truth; it contains the scheduler, waveform mode manager, signal processor and track manager. Because of this boundary, the radar side can later be driven by recorded or live hardware data with no changes.

RadarSim also models the radar it is meant to become: a short-range **campus radar on a software-defined radio** (5.8 GHz, 20 MS/s, 12-bit ADC, two coherent channels, 1 W) detecting drones, people and cars over ground clutter ([docs/campus_radar.md](docs/campus_radar.md)). Its radar side is **ported to C++** and checked block by block against golden vectors from the MATLAB code ([docs/cpp_port.md](docs/cpp_port.md)). [docs/field_validation.md](docs/field_validation.md) lists the field tests, with pass/fail numbers, that will show the hardware works.

![PPI of the baseline scenario](docs/img/ppi_baseline.png)

## Features

- **Scene generator** (`+scene`) covers targets with Swerling 0–4 fluctuation and four-ray sea multipath. Targets can fly constant velocity, timed waypoints or paths at a set speed, and can appear or disappear mid-run. Sea clutter uses NRL or GIT reflectivity, compound-Gaussian K-distributed amplitude with range folding, and a Gaussian Doppler spectrum, all set by the Douglas sea state. Self-screening and stand-off spot noise jammers are supported. For short-range land use there is constant-gamma ground clutter with stationary discretes, and direct transmit-to-receive leakage for full-duplex radios. The front end models the antenna (Gaussian beam, tapered aperture, linear array or a measured table, all with monopulse), receiver noise from a link budget, an optional auxiliary channel, and optional receiver impairments (ADC quantization and clipping, I/Q imbalance, DC offset, monopulse channel mismatch).
- **Waveform mode manager** (`+waveform`) supports LFM, P4/Barker13 phase codes, LFM with stepped P4 phase, and stepped LFM. Each mode sets the pulse, PRF and pulses per dwell, and search, track and home-on-jam dwells can each use a different mode. A mode can also use staggered PRFs, cycling dwell to dwell to fill MTI blind speeds. Frequency agility is also handled here.
- **Signal processor** (`+sigproc`) runs pulse compression, a 2- or 3-pulse MTI or a zero-Doppler canceler, the Doppler FFT, and 2-D CFAR (CA, GOCA, SOCA or OS) with closed-form thresholds. It then does range/Doppler sidelobe blanking, parabolic range interpolation and monopulse azimuth. The sidelobe canceler and the jam strobe measurement also live here. The numeric core compiles to C with MATLAB Coder (`tools/build_mex.m`), and the compiled version is verified identical to the MATLAB code.
- **Track manager** (`+tracker`) uses a constant-velocity Kalman filter (Joseph form), or a two-model IMM for maneuvering targets, with chi-square gating and nearest-neighbor association. Tracks go from tentative to confirmed to deleted. A separate angle-only track handles home-on-jam.
- **Scheduler** (`+scheduler`) runs the search raster and interleaves track revisits, either every frame or adaptively when a track's predicted uncertainty calls for one. It can also track while scanning on a fixed dwell clock (`sched.dwell_slot`, 10 Hz on the campus radar), add home-on-jam dwells, and enforce a per-frame track dwell budget.
- **Configuration** (`+config`) keeps every parameter in one documented file. Scenarios override parts of it, and any run can override any parameter by dotted path, e.g. `'proc.cfar.type', 'OS'`. Typos are caught and the closest valid name is suggested.
- **Scenarios** (`+scenarios`) come as ten ready-made test cases plus an annotated template. Geometry is given in range/azimuth, x/y, waypoints or paths, drawn with the mouse in `viz.ScenarioEditor`, or written as JSON. `viz.scenario` previews it without running anything.
- **Scoring** (`+metrics`) measures search Pd, track coverage, track accuracy, false tracks, empirical CFAR Pfa, clutter statistics against the model, burn-through range and home-on-jam accuracy.
- **Hardware path** (`+frontend`): record/replay front ends reproduce a run exactly from IQ alone, `HardwareTemplate` is a skeleton for a real exciter/receiver, and `waveform.export` writes transmit samples for an SDR. [docs/hardware.md](docs/hardware.md) maps every parameter to hardware and lists the calibrations needed.
- **C++ port** (`cpp/`) covers the radar side in C++17: waveform design, the signal processor, beam merge, CV/IMM tracking, the scheduler and the controller. A GoogleTest suite checks it against golden vectors exported from MATLAB (`tools/export_golden.m`), and a skeleton front end lays out the radio driver.
- **Field tools** take the radio's recordings (`.npy`) back into the MATLAB radar (`frontend.loadRecording`), turn GPS logs into truth targets (`scene.gpsTarget`), and count empty-scene false alarms (`metrics.falseAlarmRate`). The radio and the simulation share one configuration file (`config.toText` / `fromText`).
- **Tests:** 87 MATLAB tests (`runTests`): unit, integration, end-to-end, code quality, and cross-checks against MathWorks toolbox implementations. There are also 26 C++ tests against the golden vectors.

Every model and algorithm cites its source in its help text. The full list is in [docs/references.md](docs/references.md).

## Quick start

Requires MATLAB R2022a or newer and no toolboxes. MATLAB Coder is needed only for the optional C build. The cross-checks in `tests/test_crosscheck.m` use the Phased Array System, Radar and Sensor Fusion and Tracking toolboxes when they are installed and are skipped otherwise. The C++ port needs a C++17 compiler and CMake. Clone the repository and run `setup`, or install a released `RadarSim-x.y.z.mltbx` (built by `tools/package_toolbox.m`) by double-clicking it.

```matlab
setup                                   % add the repo to the path
scenarios.list()                        % available scenarios
viz.scenario('crossing')                % preview a scenario's geometry
res = runScenario('crossing');          % run it: live PPI, results, figures
res = runScenario('sea_clutter', 'proc.cfar.type', 'CA', 'env.sea_state', 5);   % change anything
runTests                                % unit + end-to-end tests
```

New here? [docs/tutorial.md](docs/tutorial.md) is a guided tour: your own geometry, clutter and CFAR, jamming and ECCM, waveforms, radar time, and the hardware path.

`runScenario` prints the setup (link budget, waveform table, clutter profile, targets, jammers) and then the results:

```text
Simulated 15.0 s in 22.4 s: 1472 search, 878 track, 0 home-on-jam dwells

--- Confirmed tracks ---
    Track    Target    Updates    RMS_pos_err_m    RMS_vel_err_m_s    Confirmed_at_s
      1      {'T4'}      177         0.42659            0.2868            0.4384
      ...
Targets tracked: 5 of 5
Confirmed false tracks (RMS error > 500 m): 0
```

## The campus radar

`scenarios.campus` is the radar this project is building toward. An SDR on a 10 m rooftop drives 8-element patch arrays for transmit and receive. It scans ±45° in 8 beams on a 10 Hz dwell clock, against two small drones, three walkers, a cyclist and a car over ground clutter.

```matlab
metrics.performance('campus')                      % link budget, resolution, detection ranges
run examples/campus_design.m                       % why this waveform (docs/img/campus_design.png)
runScenario('campus', 'sim.video', 'campus.mp4')   % 20 s run, recorded at 10 Hz
```

![Campus run](docs/img/video_campus.png)

| | |
|---|---|
| Radio | 5.8 GHz ISM, 20 MS/s, 12-bit ADC, 2 coherent receive channels, 1 W, full duplex with −60 dB isolation |
| Waveform | 15 MHz LFM, 5 µs, PRF 12.5 kHz, 1024 pulses: 10 m and 0.32 m/s resolution, ±162 m/s unambiguous |
| Detection range, Pd 0.9 | 0.5 km for a 0.02 m² drone, 1.1 km for a person, 2.2 km for a car (receive gate at 1.6 km) |
| Processing | zero-Doppler canceler, range-only GOCA CFAR at Pfa 1e-7, IMM tracking while scanning |

[docs/campus_radar.md](docs/campus_radar.md) derives these numbers from the radio's limits: the link budget, the ADC's dynamic range against the transmit leakage, and the waveform's ambiguity and Doppler resolution. It also lists what is still open, chiefly regulatory EIRP and a fast enough positioner.

## C++ port

`cpp/` holds the radar side in C++17: waveform design, the full signal processor, beam merge, CV and IMM tracking, the scheduler and the controller, plus a documented skeleton for the radio driver. `tools/export_golden.m` writes each block's output from the MATLAB code (int16 IQ, then range-Doppler map, CFAR peaks, detections and tracks), and a GoogleTest suite checks the C++ against it.

```text
cmake -S cpp -B build -G Ninja && cmake --build build && ctest --test-dir build
build/radarsim_replay cpp/test/golden/campus       # per-block timing against the 100 ms dwell slot
```

One dwell (2 channels × 1024 pulses × 213 samples) takes 20 ms in single precision on one desktop core. [docs/cpp_port.md](docs/cpp_port.md) has the block diagram, the interface control table and the 10 Hz frame timeline. For every block, the table gives inputs, outputs, sizes, rates, state, golden file and test.

## How it fits together

```mermaid
flowchart LR
    SCH["Scheduler"] -- dwell request --> WFM["Waveform<br/>manager"]
    WFM -- dwell + waveform --> SC["Scene<br/>(front end)"]
    SC -- "IQ cube Σ, Δ, aux" --> SP["Signal<br/>processor"]
    SP -- detections --> TM["Track<br/>manager"]
    TM -- predicted tracks --> SCH
    SC -. truth .-> MET["Metrics"]
    TM -. tracks .-> MET
```

Each frame is a segment of search beams, then track revisits (every confirmed track, or with adaptive revisits only those that need one), then an optional home-on-jam dwell, then track deletion. [docs/architecture.md](docs/architecture.md) describes the interface structs (dwell request, IQ cube, detection, track) and how to connect a hardware front end.

## Repository layout

```text
runScenario.m        run a scenario and score it
RadarController.m    the radar computer: scheduler + waveforms + processor + tracker
setup.m, runTests.m
+config/             defaults.m (every parameter, documented), build, set, merge, derive, validate, preset, toText/fromText
+scenarios/          one file per scenario, template.m, list, load, fromFile/toFile (JSON)
+scene/              Scene (front end), target, jammer, gpsTarget, receiver impairments, +sea/ and +ground/ clutter
+antenna/            pattern models (Gaussian, aperture, array, measured table) and calibration
+waveform/           mode, design, generate, export, WaveformManager
+sigproc/            SignalProcessor, processDwell (code-gen core), rangeDoppler, cfar2d, cfarAlpha, ...
+tracker/            TrackManager, AngleTracker, Kalman and IMM filter functions
+scheduler/          Scheduler
+frontend/           Recorder, Replay, HardwareTemplate, loadRecording (radio recordings)
+metrics/            scoring, diagnostics, Pd/Pfa tests, performance calculator
+viz/                Console, ScenarioEditor, ppi, scenario, timeline, waveforms, rangeDoppler, ...
+util/               coordinates, dB, windows, constants
examples/            quickstart, custom scenario, sweeps, Pd/Pfa, waveforms, impairments, record/replay, scenarios/*.json
tests/               matlab.unittest suites
docs/                tutorial.md, architecture.md, hardware.md, campus_radar.md, cpp_port.md, field_validation.md,
                     parameters.md, references.md, roadmap.md, img/
tools/               make_param_docs.m (docs/parameters.md), build_mex.m (C / MEX of the processor core),
                     export_golden.m (C++ golden vectors), package_toolbox.m (installable .mltbx)
cpp/                 C++17 port of the radar side: include/radarsim, src, test (GoogleTest + golden vectors), apps
legacy/              the original single-file simulator
```

## Configuration

Every parameter lives in [`+config/defaults.m`](+config/defaults.m) with a comment giving its unit and meaning. [docs/parameters.md](docs/parameters.md) lists all of them with their defaults and is generated from that file. They are grouped into sections:

| Section | What it controls |
|---|---|
| `radar` | carrier, sample rate, link budget (Pt, G, NF, losses), beamwidth, sidelobes, monopulse slope, height, polarization, auxiliary channel, receiver impairments |
| `waveform` | waveform **modes** and which dwell type uses which |
| `proc` | MTI, clutter notch, CFAR type, Pfa and window, sidelobe blanking, beam merge, compiled core |
| `sched` | search sector and beam spacing, beams per segment, dwell clock, track azimuth limit, revisit mode and budget |
| `track` | filter (CV or IMM), process noise, measurement accuracy, gate, confirm/delete rules, initiation |
| `eccm` | frequency agility, sidelobe canceler, home-on-jam |
| `env` | sea state, reflectivity model, wind direction, multipath, ground clutter |
| `sim` | duration, seed, live display (PPI or console), plotting, diagnostics |

Overrides are applied in this order: defaults, then scenario `params`, then name-value pairs passed to `runScenario`:

```matlab
res = runScenario('baseline', 'radar.Pt', 200, 'proc.mti', '3pulse', 'sim.duration', 30);
```

A new waveform mode is added and assigned like this:

```matlab
scn = scenarios.baseline();
scn.params.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, 'PRF', 4.5e3, 'pulses', 32);
runScenario(scn);
```

## Writing a scenario

Copy [`+scenarios/template.m`](+scenarios/template.m) to `+scenarios/my_case.m` and edit it. A scenario is a struct with `name`, `description`, `targets`, `jammers` and `params`:

```matlab
function scn = my_case()
scn.name = 'my_case';
scn.description = 'Inbound pair and a crossing target.';
scn.targets = [
    scene.target('name', 'A', 'range', 18e3, 'az', -10, 'speed', 200, 'heading', 170, 'rcs', 2)
    scene.target('name', 'B', 'pos', [-6e3 9e3], 'vel', [120 0], 'swerling', 1)
    scene.target('name', 'C', 'waypoints', [0 5e3 12e3; 6 5e3 10e3; 15 7e3 9e3], 't_on', 2)
];
scn.jammers = scene.jammer('type', 'SSJ', 'host', 'A', 'jnr_dB', 30);
scn.params.env.sea_state = 2;
end
```

Then run `viz.scenario('my_case')` to check the geometry and `runScenario('my_case')` to run it. A scenario can also be built inline in a script; see [`examples/custom_scenario.m`](examples/custom_scenario.m).

Positions can be given in x/y (`'pos'`, `'waypoints'`, `'path'`) or in range/azimuth (`'range'`/`'az'`, `'waypoints_polar'` as `[t R az]` rows, `'path_polar'`).

### Drawing a scenario

`viz.ScenarioEditor` (or `viz.ScenarioEditor('baseline')` to keep a scenario's radar settings) opens the coverage map. Left-click to lay out a target's path and right-click to start the next target. Set each target's speed, RCS, Swerling case, altitude and appearance time in the panel, then preview, run, or save the result as JSON.

![Scenario editor](docs/img/scenario_editor.png)

### Scenarios as JSON

The same scenario can be written as a JSON file and run directly. This is handy for keeping geometry out of code or sharing it with other tools:

```json
{
  "name": "harbor",
  "targets": [
    {"name": "Boat1", "path": [[-4000, 6000], [2000, 6000], [2000, 9000]], "speed": 15, "rcs": 20, "alt": 4},
    {"name": "Helo", "waypoints_polar": [[0, 9000, -10], [15, 9300, -2], [30, 9600, 6]], "swerling": 1},
    {"name": "Late", "range": 18000, "az": -30, "speed": 160, "heading": 120, "t_on": 6}
  ],
  "params": {"env": {"sea_state": 2}, "proc": {"mti": "3pulse"}, "track": {"filter": "imm"}}
}
```

```matlab
runScenario('examples/scenarios/harbor.json')
scenarios.toFile('maneuver', 'maneuver.json')   % any scenario to JSON
```

### Included scenarios

| Scenario | What it exercises |
|---|---|
| `baseline` | five air targets 9–25 km in receiver noise; the reference case |
| `sea_clutter` | sea state 3 from a 20 m mast, plus a slow boat near the clutter ridge; range-only OS-CFAR and a 3-pulse MTI hold the false alarm rate at the noise-only level |
| `crossing` | two aircraft crossing within ~300 m, plus an overtaking pair on one bearing (association) |
| `maneuver` | a fighter in a 6 g turn and a helicopter flying a box (paths), a target that doubles its speed (waypoints); the IMM filter holds what a low-q CV filter drops |
| `ssj` | 40 dB self-screening jammer on T2, with home-on-jam |
| `soj` | 60 dB stand-off jammer at 45 km, with sidelobe canceler and home-on-jam |
| `popup` | Swerling 1 sea skimmer and pop-up appearing mid-run, faster than the unambiguous velocity (aliased Doppler, MTI blind speeds) |
| `formation` | two-ship formations: resolved in range, unresolved in angle |
| `raid` | sixteen aircraft in four groups; adaptive track revisits keep the search going |
| `campus` | the SDR radar: drones, walkers, a cyclist and a car over ground clutter and transmit leakage; track while scan on a 10 Hz dwell clock |
| `template` | annotated starting point |

## Examples

| Script | |
|---|---|
| `examples/quickstart.m` | list, preview, run and override |
| `examples/custom_scenario.m` | scenario built inline in a script |
| `examples/waveform_comparison.m` | pulse types: I/Q, phase, spectrogram, matched filter |
| `examples/cfar_pfa_test.m` | measured Pfa of each CFAR type in noise and in clutter |
| `examples/pd_vs_snr.m` | measured Pd vs SNR through the whole chain against CA-CFAR theory |
| `examples/receiver_impairments.m` | cost of ADC bits/headroom, I/Q imbalance, DC offset and monopulse mismatch |
| `examples/sea_state_sweep.m` | sea states 0–6: Pd, coverage, false alarms, clutter statistics |
| `examples/jamming_sweep.m` | SSJ/SOJ vs J/N and the ECCM options |
| `examples/record_and_replay.m` | record IQ, replay it into a new radar, identical tracks |
| `examples/scenario_summary.m` | runs every scenario and prints one summary table (a quick regression check) |
| `examples/campus_design.m` | the campus radar's link budget, ADC dynamic range, range and Doppler responses |
| `examples/make_docs_figures.m` | regenerates the figures in this README |

**Antenna modeling.** `radar.antenna.type` selects the pattern model:

- `'gaussian'`: the default, the textbook idealization the validation used.
- `'aperture'`: a continuous tapered aperture with real sidelobes.
- `'array'`: an N-element linear array with taper, element pattern, and electronic or mechanical scan. Electronic scan broadens the beam off boresight and adds scan loss, and the array uses phase-comparison monopulse from its two halves.
- `'table'`: a measured pattern loaded from a CSV file.

The signal processor converts monopulse ratios to angles with a per-scan-angle calibration table, as a real radar would. `viz.AntennaExplorer` shows the sum and difference patterns, the monopulse curve, every search beam's footprint with the crossover loss, and beamwidth, slope and scan loss vs scan angle. Change any setting and it redraws; it also prints the matching `runScenario` overrides.

![Antenna explorer](docs/img/antenna_explorer.png)

**Videos.** `runScenario('ssj', 'sim.video', 'ssj.mp4')` records the run at 10 Hz of simulated time and plays back in real time. Each frame has the PPI with the beam footprints of that frame (when a radar frame spans several 0.1 s ticks, as a search segment does on the campus radar's dwell clock, it is replayed dwell by dwell with the running beam highlighted), the range-Doppler map of the most interesting dwell, the beam timeline and a status header. Every graphics object is created once and only its data is replaced, so recording adds little to a run. On a desktop the window is shown while recording, because capturing a visible window is fastest.

![Video frame](docs/img/video_frame.png)

Live display: `runScenario('raid', 'sim.display', 'console')` opens an operator console with the PPI, the latest range-Doppler map, an A-scope, a beam timeline and a live track table.

![Console](docs/img/console_raid.png)

Other tools: `metrics.performance('baseline')` prints the design numbers for every waveform mode without running a simulation: resolution, ambiguities, processing gain, CFAR threshold, Swerling 1 detection range for several RCS and Pd values, and the scan timeline. `config.describe()` lists every parameter path and its default, and `config.describe(p, 'cfar')` filters the list. `viz.timeline(res)` plots where the beam pointed over time and how radar time was split between search, track and home-on-jam dwells.

## Gallery

| | |
|---|---|
| ![Crossing geometry](docs/img/scenario_crossing.png) | ![Sea clutter PPI](docs/img/ppi_sea_clutter.png) |
| `viz.scenario('crossing')` | `sea_clutter`: tracks over sea state 3 |
| ![SSJ PPI](docs/img/ppi_ssj.png) | ![Clutter diagnostics](docs/img/sea_clutter_diag.png) |
| `ssj`: jam strobe and home-on-jam bearing | simulated clutter vs the model |
| ![Waveforms](docs/img/waveforms.png) | ![Maneuver track errors](docs/img/track_errors_maneuver.png) |
| `viz.waveforms()` | `maneuver`: IMM track error through the 6 g turn and the speed step |
| ![Timeline](docs/img/timeline_ssj.png) | ![Range-Doppler](docs/img/range_doppler.png) |
| `viz.timeline(res)`: search raster, track revisits, home-on-jam | range-Doppler map of the strongest search dwell |
| ![Raid PPI](docs/img/ppi_raid.png) | ![Maneuver PPI](docs/img/ppi_maneuver.png) |
| `raid`: sixteen tracks with velocity leaders | `maneuver`: turn, box and speed step |

![CFAR Pfa vs sea state](docs/img/sweep_pfa_vs_sea_state.png)
`examples/sea_state_sweep.m`: measured Pfa of each CFAR type with the 2-D window. In spiky K clutter every type exceeds its 1e-6 design, and the ordered-statistic CFAR is worst on the clutter ridge with this window.

![ECCM coverage](docs/img/sweep_eccm_coverage.png)
`examples/jamming_sweep.m`: track coverage with each ECCM option against self-screening and stand-off jammers.

## Results

`examples/scenario_summary.m` runs every scenario. "Held" counts targets with at least 90% track coverage.

| Scenario | Held | Min coverage | False tracks | False det/dwell | Notes |
|---|---|---|---|---|---|
| `baseline` | 5 / 5 | 100% | 0 | 0.08 | |
| `crossing` | 4 / 4 | 100% | 0 | 0.09 | no track swaps at the crossing or the overtake |
| `formation` | 2 / 4 | 80% | 0 | 0.08 | in-trail pair resolved; abreast pair (1° apart) gets one centroid track, as expected |
| `maneuver` | 3 / 3 | 100% | 0 | 0.08 | IMM filter; a CV filter with `q = 3` breaks the 3 targets into 8 tracks |
| `popup` | 3 / 3 | 100% | 0 | 0.03 | confirmed within ~0.5 s of appearing |
| `raid` | 16 / 16 | 91% | 0 | 0.08 | adaptive revisits use 10% of radar time on tracking; revisiting every frame takes 60% and holds only 13 / 16 |
| `sea_clutter` | 6 / 6 | 100% | 1 | 0.08 | sea state 3, boat included |
| `soj` | 5 / 5 | 100% | 0 | 0.08 | sidelobe canceler removes the 60 dB SOJ |
| `ssj` | 4 / 5 | 0% (T2) | 0 | 0.08 | T2 hidden (burn-through 3.5 km); home-on-jam holds its bearing to 0.36° RMS |
| `campus` | 3 / 7 | 32% (Drone1) | 1 | 0.03 | walkers and cyclist covered 88–100% of the time; the drones at 600–900 m are at the edge of their detection range (Pd 0.3–0.6), and the car is outside the sector for its first 8 s |

The design Pfa of 1e-6 over 80 000 range-Doppler cells corresponds to 0.08 false detections per dwell, which is what the noise-limited cases measure. Run times are 2–5× real time on a laptop (clutter scenarios are the slowest).

## Validation

- **Against the original simulator.** `examples/jamming_sweep.m` was run on the modular code and on the monolith in `legacy/`. They agree on noise floor rise, burn-through range, which targets are lost, and home-on-jam accuracy. The remaining differences come from the reordered random draws, for example the partial loss of T3 under the 60 dB SOJ.

  | Case | Burn-through, modular / legacy | Coverage T1–T5 (%), modular | legacy |
  |---|---|---|---|
  | SSJ 20 dB on T2 | 34.7 / 35.0 km | 100 100 100 100 100 | 100 100 100 100 100 |
  | SSJ 40 dB on T2 | 3.5 / 3.5 km | 100 0 100 100 100 | 100 0 100 100 100 |
  | SSJ 50 dB on T2 | 1.1 / 1.1 km | 100 0 100 100 0 | 100 0 100 100 0 |
  | SOJ 60 dB | – | 100 100 79 100 0 | 100 100 100 100 0 |
  | SOJ 60 dB + sidelobe canceler | – | 100 100 100 100 100 | 100 100 100 100 100 |
  | SSJ 40 dB + agility ×8 | 3.5 / 3.5 km | 100 100 100 100 100 | 100 100 100 100 100 |

  `examples/sea_state_sweep.m` uses the original processing (2-D CA-CFAR window, no MTI). It reproduces the original's clutter-limited false alarm rates and its measured CFAR Pfa:

  | Sea state | False det/dwell, modular / legacy | Pfa CA | Pfa OS | Pfa OS, clutter ridge |
  |---|---|---|---|---|
  | none | 0.09 / 0.09 | 1.49e-6 / 1.49e-6 | 1.14e-6 / 1.14e-6 | – |
  | 1 | 5.60 / 5.83 | 4.71e-4 / 4.66e-4 | 1.39e-3 / 1.38e-3 | 6.67e-2 / 6.63e-2 |
  | 3 | 11.46 / 11.07 | 1.09e-3 / 1.10e-3 | 3.47e-3 / 3.45e-3 | 8.56e-2 / 8.53e-2 |
  | 6 | 14.39 / 14.68 | 1.65e-3 / 1.67e-3 | 6.16e-3 / 6.18e-3 | 1.06e-1 / 1.07e-1 |

  The `sea_clutter` scenario's own processing (range-only OS-CFAR + 3-pulse MTI) brings sea state 3 down to 0.08 false detections per dwell, the same as receiver noise alone, with every target still held.

- **Detection performance.** `examples/pd_vs_snr.m` runs a Swerling 1 target through the full scene → processor chain. The measured Pd matches the closed-form CA-CFAR result, (1 + α/N(1+SNR))^−N, to within the sampling error. This confirms the pulse compression and Doppler gains, the CFAR threshold and the detection logic together.

  ![Pd vs SNR](docs/img/pd_vs_snr.png)

- **Against theory.** The tests check the following: the measured CFAR Pfa matches the design on independent cells; echo SNR and jammer J/N match the link budget; simulated clutter power after pulse compression matches the analytic CNR (one and eight range folds); Barker and tapered-LFM sidelobes come out at their textbook levels; and the Kalman gate statistic follows a chi-square distribution with 2 degrees of freedom.
- **Against independent implementations.** `tests/test_crosscheck.m` compares our blocks with MathWorks' own implementations of the same textbook definitions:
  - link budget: `radareqsnr`
  - LFM pulse: `phased.LinearFMWaveform`
  - matched filter: `phased.MatchedFilter`
  - range sidelobes: `ambgfun`
  - CA-CFAR thresholds and detections: `phased.CFARDetector2D`
  - Swerling 1 detection theory: `shnidman`
  - Kalman filter: `trackingKF`

  Agreement is 1e-6 dB or better, except Shnidman's fit, which is within its stated accuracy.
- **C++ against MATLAB.** The golden vectors carry the campus radar through every block. The C++ reproduces the range-Doppler map to 1e-6 per cell, the CFAR peaks and detections exactly, and track states to 1e-8, in double precision. The float build gives identical detections.
- **In the field.** [docs/field_validation.md](docs/field_validation.md) covers loopback, a corner reflector, an empty-scene false alarm count and GPS-logged movers. Each test has pass/fail numbers and the MATLAB call that scores it.
- **Radar side never sees truth.** `examples/record_and_replay.m` and `test_frontend` record the IQ from a run and replay it into a new radar with a different global random seed. The resulting tracks are identical.

## Roadmap

[docs/roadmap.md](docs/roadmap.md) lists the next steps toward a working radar (hardware front end, calibration, real-time processing) and toward more radar capability (PRF diversity, elevation, better association, clutter maps).

## Limitations

The simulator is 2-D with the radar at the origin. Antennas and monopulse are modeled in azimuth only. Targets beyond the unambiguous range fold in as second-time-around echoes. Staggered PRFs fill blind speeds, but the tracker does not combine PRFs to resolve range or Doppler ambiguity. The scheduler uses a fixed frame layout rather than a priority queue. Details are in [docs/architecture.md](docs/architecture.md#modeling-assumptions-and-limits).

## References

Key texts include Richards, *Fundamentals of Radar Signal Processing*; Ward, Tough & Watts, *Sea Clutter*; Bar-Shalom et al., *Estimation with Applications to Tracking and Navigation*; Levanon & Mozeson, *Radar Signals*; Rohling (1983) on OS-CFAR; and Gregers-Hansen & Mital (2012) on the NRL sea clutter model. The full list, and which code uses each source, is in [docs/references.md](docs/references.md).

## License

MIT, see [LICENSE](LICENSE). Changes are listed in [CHANGELOG.md](CHANGELOG.md).
