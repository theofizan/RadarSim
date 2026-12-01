# Field validation plan: campus SDR radar

The simulation, the MATLAB reference and the C++ port agree with each other (golden vectors,
`cpp/test`) and with MathWorks' independent implementations (`tests/test_crosscheck.m`). None of
that shows the radar works. These tests do. Each gives a number the hardware must meet, how to
measure it, and the MATLAB call that scores it. Run them in order: each one assumes the ones
before it passed.

Every dwell the radar makes is recorded (`saveIq16`, the `.npy` layout of
`cpp/test/golden/campus`) so the same data can be re-processed by the MATLAB reference:

```matlab
cubes = frontend.loadRecording('rec/2026-12-05_walk');     % dwell<k>.cfg + _sum/_del.npy
p = config.build('campus');                                % the same parameters the radio ran
fe = frontend.Replay(cubes);                               % then RadarController as usual
```

Design numbers the tests refer to come from `metrics.performance('campus')`.

| # | Test | Needs | Duration |
|---|---|---|---|
| 0 | Bring-up: levels and timing | radio, laptop | 1 h |
| 1 | RF loopback | attenuators, splitter, two coax cables | 2 h |
| 2 | Corner reflector | trihedral (0.3 m edge), cart or pole, tape or RTK GPS | half a day |
| 3 | Empty-scene false alarms | quiet site or antenna tilted to the sky | 30 min |
| 4 | Clutter and leakage characterization | campus site, no movers | 30 min |
| 5 | GPS-logged movers | RTK or phone GPS loggers, a walker, a bike, a car, a drone with flight log | half a day |

## 0. Bring-up: levels and timing

Purpose: the receive chain is set where section 3 of [campus_radar.md](campus_radar.md) says it
must be, and the 10 Hz dwell clock holds.

Procedure: radiate into the scene for 1 minute and record. Then mute the PA and record 1 more minute.

| Check | Pass |
|---|---|
| Thermal noise rms (PA muted), per I/Q component | 0.3–1.0 LSB (design 0.36) |
| Peak code with the PA on, over the whole minute | < 70% of full scale (< 1434 of 2048): no clipping |
| Dwell slot | every dwell starts 100 ms ± 1 ms after the previous |
| Processing time per dwell (C++ `process`), 99.9th percentile | < 100 ms |
| Dropped or late cubes | 0 in 600 dwells |

## 1. RF loopback

Purpose: timing, waveform, matched filter, channel matching and the Doppler axis, without
antennas, clutter or targets.

Setup: TX → 60 dB of fixed attenuation → step attenuator → 2-way splitter → both receive channels
(Σ and Δ inputs), through a coax delay line of known length. Use `proc.mti = 'none'` and
`proc.notch_v = 0` (the loopback is at zero Doppler, so the canceler would remove it).

| Check | How | Pass |
|---|---|---|
| Range zero | Peak bin with a short cable; record the offset as the fixed TX→RX latency and subtract it | after correction, a second cable (e.g. +20 m, v_f 0.66 → +4.5 m apparent) lands within ±0.25 bin (±1.9 m) of its electrical length |
| Pulse compression gain | Compressed peak over the compressed noise (median of the noise-only map), vs uncompressed SNR | 18.6 ± 0.5 dB (`wf.pc_gain`) |
| Peak range sidelobe | Range cut through the peak | ≤ −35 dB (design −38.9 dB; the radio's filters add ripple) |
| Linearity | 10 dB attenuator steps, peak vs attenuation | within ±0.5 dB of the line until the noise; no compression at the strongest step |
| Doppler axis and sign | Offset the TX digitally by +1000 Hz (an inbound target) | peak at Doppler bin floor(M/2) + 81.9 → bin 593–594 (0-based), velocity +25.8 m/s (closing positive) |
| Channel match | Δ/Σ ratio with the same signal in both | record gain and phase as `radar.mono_gain_error_dB`, `radar.mono_phase_error_deg`; drift < 0.2 dB and 2° over 10 min |

## 2. Corner reflector

Purpose: absolute sensitivity (the link budget), range accuracy, monopulse angle and the
boresight bearing.

Target: trihedral, inside edge a = 0.30 m. σ = 4π a⁴ / (3 λ²) = 12.7 m² (11 dBsm) at
5.8 GHz, within 1 dB over ±10° of its axis. (A 0.15 m edge gives 0.79 m².)

The canceler removes anything stationary, so either:
- **A. Move it** (preferred): on a cart pushed radially at 0.5–1.5 m/s, logged by RTK GPS or by
  tape marks and video
- **B. Keep it stationary** with `proc.mti = 'none'` at ranges beyond 800 m, where the leakage's
  range sidelobes (one pulse length, 750 m) have ended. Record the clutter alone first and
  subtract it in power.

Predicted SNR in the range-Doppler cell (no extra loss, target on bin and beam center),
SNR = snr_const σ Gp / R⁴ with 47.4 dB of processing gain:

| Range | 200 m | 400 m | 800 m |
|---|---|---|---|
| 12.7 m² trihedral | 69.6 dB | 57.6 dB | 45.6 dB |

| Check | How | Pass |
|---|---|---|
| Sensitivity | Measured SNR at 400 m vs the prediction | within ±3 dB (anything outside means a gain, loss or noise figure error: find it before going on) |
| Range law | 200 m and 800 m against the R⁻⁴ line through the 400 m point | within ±2 dB |
| Range accuracy | Detection range vs surveyed range | ≤ 2 m rms (design σ_R 3 m) |
| Boresight | Reflector's surveyed bearing minus measured azimuth | record it: `scene.gpsTarget`'s boresight argument |
| Monopulse slope | Step the antenna ±6° in 1° steps across the reflector; fit Δ/Σ vs offset | within 15% of 1.43 (`hw.km`); store the fitted value in the antenna calibration |
| Angle accuracy | After calibration, within ±0.4 beamwidths of beam center | ≤ 1.3° (0.1 beamwidth) rms |

## 3. Empty-scene false alarms

Purpose: the CFAR holds its design false alarm rate on the real receiver and on the real
clutter, which no simulation can promise.

The design is Pfa = 1e-7 on 164,000 tested cells per dwell: 0.016 false detections per dwell.
A 30-count measurement needs ~1,800 dwells (3 minutes at 10 Hz).

```matlab
fa = metrics.falseAlarmRate(p, frontend.loadRecording('rec/empty'), ...
    'calibration', frontend.loadRecording('rec/noise_cal'))
```

| Run | Pass |
|---|---|
| a. PA muted (receiver noise), 3,000 dwells | Pfa within [0.5, 2] × 1e-7 (`fa.pass`); noise rise std < 0.2 dB over the run |
| b. PA on, quiet scene (dawn, or antenna tilted 20° up), 6,000 dwells | false detections per dwell ≤ 3 × run a; confirmed false tracks ≤ 1 per 10 minutes |

Simulation reference (same parameters, 300 dwells each): see
[the results below](#simulated-reference-numbers).

## 4. Clutter and leakage characterization

Purpose: replace the simulation's assumed environment with the measured one. Afterward, the
simulation can predict test 5 before it is run.

Procedure: 2 minutes in each of the 8 beams with no movers in the scene, plus 2 minutes with
`proc.mti = 'none'`. Measure:
- leakage power at zero Doppler, range bins 0–100 → `radar.leakage_dB`
- leakage Doppler spread → `radar.leakage_jitter_deg`
- clutter-to-noise per range bin → `env.ground.gamma_dB` (fit sigma0 = γ sin ψ)
- clutter Doppler width → `env.ground.spread_mps`
- the bright stationary returns → `env.ground.discretes` and their RCS

Repeat the clutter measurement on a calm and a windy day. Above ~0.4 m/s rms spread, the
simulation loses walkers over foliage (section 6 of [campus_radar.md](campus_radar.md)): set
`env.ground.spread_mps` to the measured value before predicting test 5, and log the wind during
test 5.

The pass criterion is the canceler residual: after `mti = 'mean'`, the zero-Doppler ±1 bin power
in range bins 30–200 must be within 3 dB of the noise floor. `tests/test_campus.m` checks the
same thing in simulation (residual leakage ≤ −45 dB).

## 5. GPS-logged movers

Purpose: the end-to-end result, detection and tracking of the targets the radar exists for,
scored against independent truth. Compare it with the simulation of the same geometry.

Setup:
- **Time.** Radar host time from GPS (PPS) or NTP, to < 10 ms. At 12 m/s, 10 ms is 0.12 m.
- **Truth.** RTK GPS on each mover (2 cm), or phone GPS (3–5 m: then widen the position
  criterion by the GPS error).
- **Geometry.** Survey the radar's position. Take its boresight bearing from test 2.
- **Runs**, 10 minutes each:
  - a walker on radial and tangential legs at 100–600 m
  - a cyclist at 200–800 m
  - a car on the ring road
  - a small quadcopter flying its logged route at 30–60 m altitude, 100–600 m out

```matlab
walker = scene.gpsTarget('rec/walk_gps.csv', radar_latlon, boresight_deg, 't0', t_first_dwell, ...
    'name', 'Walker', 'rcs', 0.5, 'swerling', 1);
scn = scenarios.campus(); scn.targets = walker;        % field truth in a scenario
% replay the recording through the MATLAB radar and score it as any simulated run:
% metrics.scoreDwell / trackScores / coverage with p.sim.score
```

| Target | Check | Pass |
|---|---|---|
| Walker, ≤ 600 m | search Pd per scan | ≥ 0.8 |
| | track confirmed after entering coverage | within 3 scans (2.4 s) |
| | coverage (time tracked / time in sector) | ≥ 90% |
| | position error rms (RTK truth) | ≤ 5 m |
| | velocity error rms | ≤ 0.5 m/s |
| Cyclist, ≤ 800 m | search Pd | ≥ 0.9 |
| Car, ≤ 1.5 km | search Pd | ≥ 0.9 |
| Quadcopter (~0.02 m²), ≤ 400 m | search Pd | ≥ 0.7 (design: 0.9 at 0.5 km with 3 dB of losses) |
| All | measured Pd vs the simulation of the same geometry, with the parameters from test 4 | within ±0.15 |

The last row is the one that matters most. When it holds, the simulation is a validated model of
the radar, and design changes can be judged in MATLAB before they are built.

## Simulated reference numbers

To be compared with tests 3a and 3b. Campus preset, 300 dwells each, 12-bit ADC, from
`metrics.falseAlarmRate` on simulated cubes:

| Run | False detections | Per dwell | Pfa (95% interval) | Noise rise |
|---|---|---|---|---|
| receiver noise only | 2 (4.9 expected) | 0.007 | 4.1e-8 (4.9e-9 – 1.5e-7) | 0.04 dB |
| leakage + ground clutter, no targets | 8 | 0.027 | 1.6e-7 (7.0e-8 – 3.2e-7) | 1.39 dB |

With the scene, the rate is 1.6× the design, inside test 3b's 3× allowance. The 1.4 dB noise rise
is the ADC's quantization noise, which appears once the leakage dithers the converter (section 3
of [campus_radar.md](campus_radar.md)). A field result far outside these numbers points at the
receiver (gain drift, spurs, AGC left on) before the CFAR.
