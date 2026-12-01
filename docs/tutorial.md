# Tutorial

This is a hands-on tour of the simulator. Every step is a command you can paste into MATLAB from the repository root. Each one takes seconds to a minute. Set `'sim.live_plot', false` to run faster without the live display.

## 1. Run the reference case

```matlab
setup
res = runScenario('baseline');
```

The printout starts with the **setup**:

- The link budget gives the single-pulse SNR per sample for 1 m² at 20 km (−5 dB by default).
- The waveform table: each mode's pulse, bandwidth, PRF, pulses per dwell, range resolution, unambiguous range and velocity, and peak range sidelobe (PSL).
- The processing settings, followed by the target list.

Then come the **results**:

- One row per confirmed track, with its RMS position and velocity error against the truth.
- Search Pd and track coverage per target.
- False detections per dwell. With a 1e-6 design Pfa over 80 000 cells, 0.08 per dwell is expected.

The figures show the PPI, the range-Doppler map of the strongest search dwell, and the track errors.

`metrics.performance('baseline')` gives the same radar's design numbers without simulating anything, including the expected detection range for each RCS and Pd.

## 2. Make your own geometry

Preview first, then run:

```matlab
viz.scenario('template')                 % annotated example, see +scenarios/template.m
viz.ScenarioEditor                       % or draw paths with the mouse and save as JSON
```

To make your own, copy `+scenarios/template.m` to `+scenarios/my_case.m` and edit the targets:

```matlab
scene.target('name', 'A', 'range', 18e3, 'az', -10, 'speed', 200, 'heading', 170, 'rcs', 2)
scene.target('name', 'B', 'waypoints_polar', [0 12e3 20; 8 10e3 5; 15 11e3 -5], 'swerling', 1)
```

or write it as JSON (`examples/scenarios/harbor.json` shows the format) and run `runScenario('my_case.json')`.

## 3. Sea clutter and the CFAR

Run the clutter scenario with the original processing, a 2-D CA-CFAR window and no MTI:

```matlab
res = runScenario('sea_clutter', 'proc.cfar.type', 'CA', 'proc.cfar.guard', [2 1], ...
    'proc.cfar.ref', [8 2], 'proc.mti', 'none', 'sim.live_plot', false);
```

There are about 11 false detections per dwell and hundreds of false tracks. The clutter ridge is narrower than one Doppler bin, so the window averages clean noise bins into the clutter bin's noise estimate and sets the threshold far too low there. The `Sea Clutter` figure shows the ridge and how well the simulated clutter matches the K-distribution model.

Now run the scenario's own processing: a range-only OS-CFAR plus a 3-pulse MTI.

```matlab
res = runScenario('sea_clutter', 'sim.live_plot', false);
```

False detections drop back to the noise-only level and every target, including the boat, is still held. `examples/cfar_pfa_test.m` measures each CFAR type's false alarm rate directly.

## 4. Jamming and ECCM

```matlab
res = runScenario('ssj', 'sim.display', 'console');
```

T2 carries a 40 dB self-screening jammer:

- The search beams around it show a raised noise floor (magenta strobes).
- T2 is never detected; its burn-through range is 3.5 km.
- Home-on-jam keeps an angle-only track on the strobe instead (the dashed bearing on the PPI).

For a stand-off jammer, compare runs with and without the sidelobe canceler:

```matlab
a = runScenario('soj', 'eccm.slc', false, 'sim.live_plot', false);
b = runScenario('soj', 'sim.live_plot', false);
[a.coverage; b.coverage]
```

`examples/jamming_sweep.m` sweeps J/N and every ECCM option.

## 5. Waveforms

```matlab
viz.waveforms()                                   % the four pulse types
scn = scenarios.baseline();
scn.params.waveform.modes.track = waveform.mode('type', 'LFM', 'tau', 10e-6, 'B', 10e6, ...
    'PRF', 4.5e3, 'pulses', 32);                  % finer range resolution for track dwells
res = runScenario(scn);
```

The setup table now lists two different modes, and track dwells use the new one.

## 6. Radar time and maneuvers

```matlab
res = runScenario('raid', 'sched.revisit', 'frame', 'sim.live_plot', false);
viz.timeline(res)
res = runScenario('raid', 'sim.live_plot', false);      % adaptive revisits
viz.timeline(res)
```

When every track is revisited every frame, 60% of radar time goes to tracking and the search slows down. With adaptive revisits, tracking takes about 10%.

```matlab
runScenario('maneuver', 'track.filter', 'cv')           % tracks break in the 6 g turn
runScenario('maneuver')                                  % IMM holds them
```

## 7. Toward hardware

```matlab
run examples/record_and_replay.m
```

This records the IQ cube of every dwell, then drives a new radar from the recording alone. The tracks come out identical, because the radar side depends only on the IQ. A hardware front end implements the same two methods; see [hardware.md](hardware.md) and `+frontend/HardwareTemplate.m`.

## 8. The campus radar, the C++ port and the field

```matlab
metrics.performance('campus')            % the SDR radar's design numbers
run examples/campus_design.m             % link budget, ADC dynamic range, range and Doppler response
res = runScenario('campus', 'sim.video', 'campus.mp4');   % drones, walkers, a cyclist, a car
viz.AntennaExplorer('campus')            % the 8-element array, its beams and monopulse
```

`scenarios.campus` is the radar this project is building: a 5.8 GHz software-defined radio on a rooftop, watching drones, people and cars over ground clutter on a 10 Hz dwell clock. Things to try:
- `'radar.adc_headroom_dB', 60`: the ADC clips on the transmit leakage and the walkers are lost
- `'env.ground.spread_mps', 0.6`: windy foliage spreads the clutter in Doppler over the walkers
- `'waveform.modes.search.pulses', 256`: 6 dB less Doppler gain, and the drones are lost

[campus_radar.md](campus_radar.md) explains each of these.

The same radar runs in C++ (`cpp/`, [cpp_port.md](cpp_port.md)). After changing a MATLAB block, run `addpath tools; export_golden` and the C++ tests will say whether the port still agrees. [field_validation.md](field_validation.md) is the plan for the hardware. Its tools are `frontend.loadRecording`, `scene.gpsTarget` and `metrics.falseAlarmRate`, which take field data back into the MATLAB radar.
