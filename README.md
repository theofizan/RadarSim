# RadarSim

A modular pulse-Doppler **search-and-track radar** simulator in MATLAB. The radar scans a sector, detects targets in raw IQ data, starts tracks on what it finds, and revisits each confirmed track with its own track dwells. The environment includes K-distributed sea clutter, noise jammers and fluctuating targets.

The code mirrors how a real radar is built. A **scene generator** produces the IQ a receiver would digitize. A **radar controller** turns that IQ into tracks without access to the truth; it contains the scheduler, waveform mode manager, signal processor and track manager. Because of this boundary, the radar side can later be driven by recorded or live hardware data with no changes.

![PPI of the baseline scenario](docs/img/ppi_baseline.png)

## Features

- **Scene generator** (`+scene`) covers targets with Swerling 0–4 fluctuation and four-ray sea multipath. Targets can fly constant velocity, timed waypoints or paths at a set speed, and can appear or disappear mid-run. Sea clutter uses NRL or GIT reflectivity, compound-Gaussian K-distributed amplitude with range folding, and a Gaussian Doppler spectrum, all set by the Douglas sea state. Self-screening and stand-off spot noise jammers are supported. The front end models a Gaussian beam with monopulse, receiver noise from a link budget, and an optional auxiliary channel.
- **Waveform mode manager** (`+waveform`) supports LFM, P4/Barker13 phase codes, LFM with stepped P4 phase, and stepped LFM. Each mode sets the pulse, PRF and pulses per dwell, and search, track and home-on-jam dwells can each use a different mode. Frequency agility is also handled here.
- **Signal processor** (`+sigproc`) runs pulse compression, a 2- or 3-pulse MTI, the Doppler FFT, and 2-D CFAR (CA, GOCA, SOCA or OS) with closed-form thresholds. It then does range/Doppler sidelobe blanking, parabolic range interpolation and monopulse azimuth. The sidelobe canceller and the jam strobe measurement also live here.
- **Track manager** (`+tracker`) uses a constant-velocity Kalman filter (Joseph form) with chi-square gating and nearest-neighbour association. Tracks go from tentative to confirmed to deleted. A separate angle-only track handles home-on-jam.
- **Scheduler** (`+scheduler`) runs the search raster, interleaves track revisits, and adds home-on-jam dwells.
- **Configuration** (`+config`) keeps every parameter in one documented file. Scenarios override parts of it, and any run can override any parameter by dotted path, e.g. `'proc.cfar.type', 'OS'`. Typos are caught and the closest valid name is suggested.
- **Scenarios** (`+scenarios`) come as nine ready-made test cases plus an annotated template. Geometry is given in range/azimuth, x/y, waypoints or paths, and `viz.scenario` previews it without running anything.
- **Scoring** (`+metrics`) measures search Pd, track coverage, track accuracy, false tracks, empirical CFAR Pfa, clutter statistics against the model, burn-through range and home-on-jam accuracy.
- **Record/replay front end** (`+frontend`) records every IQ cube and replays it into a new radar, which reproduces the run exactly.
- **Tests:** 45 unit, integration and end-to-end tests (`runTests`).

Every model and algorithm cites its source in its help text. The full list is in [docs/references.md](docs/references.md).

## Quick start

Requires MATLAB R2022a or newer and no toolboxes.

```matlab
setup                                   % add the repo to the path
scenarios.list()                        % available scenarios
viz.scenario('crossing')                % preview a scenario's geometry
res = runScenario('crossing');          % run it: live PPI, results, figures
res = runScenario('sea_clutter', 'proc.cfar.type', 'CA', 'env.sea_state', 5);   % change anything
runTests                                % unit + end-to-end tests
```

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

Each frame is a segment of search beams, then one revisit dwell per confirmed track, then an optional home-on-jam dwell, then track deletion. [docs/architecture.md](docs/architecture.md) describes the interface structs (dwell request, IQ cube, detection, track) and how to connect a hardware front end.

## Repository layout

```text
runScenario.m        run a scenario and score it
RadarController.m    the radar computer: scheduler + waveforms + processor + tracker
setup.m, runTests.m
+config/             defaults.m (every parameter, documented), build, set, merge, derive, validate
+scenarios/          one file per scenario, template.m, list, load
+scene/              Scene (front end), target, jammer, +sea/ clutter models
+waveform/           mode, design, generate, WaveformManager
+sigproc/            SignalProcessor, rangeDoppler, cfar2d, cfarAlpha, blankSidelobes, ...
+tracker/            TrackManager, AngleTracker, Kalman filter functions
+scheduler/          Scheduler
+frontend/           Recorder, Replay
+metrics/            scoring and diagnostics
+viz/                ppi, scenario, waveforms, rangeDoppler, clutterDiagnostics, ...
+util/               coordinates, dB, windows, constants
examples/            quickstart, custom scenario, sweeps, CFAR Pfa, waveforms, record/replay
tests/               matlab.unittest suites
docs/                architecture.md, references.md, img/
legacy/              the original single-file simulator
```

## Configuration

Every parameter lives in [`+config/defaults.m`](+config/defaults.m) with a comment giving its unit and meaning. They are grouped into sections:

| Section | What it controls |
|---|---|
| `radar` | carrier, sample rate, link budget (Pt, G, NF, losses), beamwidth, sidelobes, monopulse slope, height, polarization, auxiliary channel |
| `waveform` | waveform **modes** and which dwell type uses which |
| `proc` | MTI, clutter notch, CFAR type, Pfa and window, sidelobe blanking, beam merge |
| `sched` | search sector and beam spacing, beams per segment, track azimuth limit |
| `track` | process noise, measurement accuracy, gate, confirm/delete rules, initiation |
| `eccm` | frequency agility, sidelobe canceller, home-on-jam |
| `env` | sea state, reflectivity model, wind direction, multipath |
| `sim` | duration, seed, plotting, diagnostics |

Overrides are applied in this order: defaults, then scenario `params`, then name-value pairs passed to `runScenario`:

```matlab
res = runScenario('baseline', 'radar.Pt', 200, 'proc.mti', '3pulse', 'sim.duration', 30);
```

A new waveform mode is added and assigned like this:

```matlab
scn = scenarios.baseline();
scn.params.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, 'PRF', 6e3, 'pulses', 32);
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

### Included scenarios

| Scenario | What it exercises |
|---|---|
| `baseline` | five air targets 9–25 km in receiver noise; the reference case |
| `sea_clutter` | sea state 3 from a 20 m mast, plus a slow boat near the clutter ridge; range-only OS-CFAR and a 3-pulse MTI hold the false alarm rate at the noise-only level |
| `crossing` | two aircraft crossing within ~300 m, plus an overtaking pair on one bearing (association) |
| `maneuver` | a fighter breaking 90° (waypoints) and a helicopter flying a box (path) |
| `ssj` | 40 dB self-screening jammer on T2, with home-on-jam |
| `soj` | 60 dB stand-off jammer at 45 km, with sidelobe canceller and home-on-jam |
| `popup` | Swerling 1 sea skimmer and pop-up appearing mid-run, faster than the unambiguous velocity (aliased Doppler, MTI blind speeds) |
| `formation` | two-ship formations: resolved in range, unresolved in angle |
| `template` | annotated starting point |

## Examples

| Script | |
|---|---|
| `examples/quickstart.m` | list, preview, run and override |
| `examples/custom_scenario.m` | scenario built inline in a script |
| `examples/waveform_comparison.m` | pulse types: I/Q, phase, spectrogram, matched filter |
| `examples/cfar_pfa_test.m` | measured Pfa of each CFAR type in noise and in clutter |
| `examples/sea_state_sweep.m` | sea states 0–6: Pd, coverage, false alarms, clutter statistics |
| `examples/jamming_sweep.m` | SSJ/SOJ vs J/N and the ECCM options |
| `examples/record_and_replay.m` | record IQ, replay it into a new radar, identical tracks |
| `examples/make_docs_figures.m` | regenerates the figures in this README |

## Gallery

| | |
|---|---|
| ![Crossing geometry](docs/img/scenario_crossing.png) | ![Sea clutter PPI](docs/img/ppi_sea_clutter.png) |
| `viz.scenario('crossing')` | `sea_clutter`: tracks over sea state 3 |
| ![SSJ PPI](docs/img/ppi_ssj.png) | ![Clutter diagnostics](docs/img/sea_clutter_diag.png) |
| `ssj`: jam strobe and home-on-jam bearing | simulated clutter vs the model |
| ![Waveforms](docs/img/waveforms.png) | ![Maneuver track errors](docs/img/track_errors_maneuver.png) |
| `viz.waveforms()` | constant-velocity filter lag through the turns |

## Limitations

The simulator is 2-D with the radar at the origin. The antenna is a Gaussian beam with monopulse in azimuth only. Targets beyond the unambiguous range are not folded in, although clutter is. The scheduler uses a fixed frame layout rather than a priority queue. Details are in [docs/architecture.md](docs/architecture.md#modelling-assumptions-and-limits).

## References

Key texts include Richards, *Fundamentals of Radar Signal Processing*; Ward, Tough & Watts, *Sea Clutter*; Bar-Shalom et al., *Estimation with Applications to Tracking and Navigation*; Levanon & Mozeson, *Radar Signals*; Rohling (1983) on OS-CFAR; and Gregers-Hansen & Mital (2012) on the NRL sea clutter model. The full list, and which code uses each source, is in [docs/references.md](docs/references.md).

## License

MIT, see [LICENSE](LICENSE).
