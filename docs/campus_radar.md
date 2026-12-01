# The campus radar: design from the radio's limits

This is the radar RadarSim is now aimed at: a short-range radar built from a software-defined
radio (SDR), detecting small drones, people and cars over ground clutter out to ~1.5 km. The
parameters are in `config.preset('campus_sdr')`, the scene in `scenarios.campus`. This page
derives them from the hardware's limits, justifies the waveform, and lists what the design
leaves open. The C++ port is in [cpp_port.md](cpp_port.md). How to show on the real hardware
that it works is in [field_validation.md](field_validation.md).

```matlab
metrics.performance('campus')               % design numbers
run examples/campus_design.m                 % the four panels below
runScenario('campus')                        % 20 s with drones, walkers, a cyclist and a car
viz.AntennaExplorer('campus')                % array pattern, footprints, monopulse
```

![Campus radar design](img/campus_design.png)

## 1. Start from the radio

| Limit | Value used | Why it matters |
|---|---|---|
| Instantaneous bandwidth | 20 MS/s complex | sets range bin 7.5 m and the noise bandwidth |
| ADC | 12 bit per I/Q | dynamic range: leakage, clutter and noise share 72 dB |
| Coherent receive channels | 2 | sum and difference (monopulse) from the two halves of the array |
| Transmit power | 1 W (30 dBm) | a low-cost 5.8 GHz Wi-Fi power amplifier after the SDR |
| Band | 5.8 GHz ISM (5.725–5.875 GHz) | 150 MHz available, a 15 MHz chirp fits with margin |
| TX/RX isolation | −60 dB | separate patch arrays side by side; the radio is full duplex |

Radios that meet this: USRP B210 (AD9361, 2×2, 12-bit, 56 MHz), bladeRF 2.0 micro (AD9361,
2×2), ADALM-Pluto rev. C/D (AD9363, 2×2 with the second channel enabled, 20 MHz). All tune to
5.8 GHz.

> **Regulatory.** 1 W into a 20 dBi array is 50 dBm EIRP. That is orders of magnitude above
> what the FCC allows for unlicensed field-disturbance sensors in the 5.8 GHz ISM band. Before
> radiating, go through the university's spectrum or research compliance office. An FCC Part 5
> experimental license is the usual route for university radar work; otherwise test at an EIRP
> that meets the unlicensed limits, and accept the range loss (−10 dB of power costs 44% of the
> detection range).

## 2. Link budget

Single-pulse SNR per sample: SNR = Pt G² λ² σ / ((4π)³ R⁴ k T0 F fs L), with fs as the noise
bandwidth (`config.derive`). Coherent gain: pulse compression (B·τ = 75, 18.6 dB with the
Hamming taper) times the Hamming-windowed 1024-pulse Doppler FFT (28.8 dB), so 47.4 dB in all.
With 3 dB of extra losses (target off bin center and off beam center) and the CFAR's
requirement for Swerling 1 at Pfa 1e-7 (15.3 dB for Pd 0.5, 23.7 dB for Pd 0.9), the detection
ranges are:

| Target | RCS | Pd 0.5 | Pd 0.9 |
|---|---|---|---|
| small quadcopter | 0.02 m² | 0.8 km | 0.5 km |
| person | 0.5 m² | 1.7 km | 1.1 km |
| car | 10 m² | 3.6 km | 2.2 km |

Ranges beyond 1.6 km are cut off by the receive gate (section 4). The ADC costs another
~1.4–2 dB (section 3), about 10% of range. The simulation agrees: in `scenarios.campus` the
drones at 600–900 m are detected on 30–60% of the scans, the walkers and the cyclist on all of
them.

Raising the drone range would take, cheapest first: a longer dwell (Doppler gain grows
10 log M, but the 10 Hz dwell clock caps the CPI at ~90 ms); more antenna gain (more
elements, which also narrows the beam and lengthens the scan); more power (regulatory, and
more leakage).

## 3. Dynamic range at the ADC

The transmit leakage arrives at 65 dB over the thermal noise in every sample. Nearby buildings
add up to ~46 dB. So the receive chain has to put full scale ~75 dB above the noise to avoid
clipping, which leaves the thermal noise at only 0.36 LSB rms with 12 bits. Quantization noise
(1/12 LSB² per component) is then within 2 dB of the thermal noise, and the SNR loss is
1.4–2.1 dB: the simulation's noise floor rises by 1.4 dB once the leakage dithers the ADC.

This is the design's tightest constraint. The fixes, in order of effectiveness:
1. More isolation: absorber between the arrays, a metal fence, more spacing. Every 10 dB of
   isolation buys back 10 dB of headroom.
2. Analog leakage cancellation ahead of the LNA: a coupled, phase- and amplitude-adjusted copy
   of the transmit signal, typically worth 20–30 dB.
3. A 14- or 16-bit receiver.
4. Less transmit power, which costs range one for one.

The model: `radar.adc_bits`, `radar.adc_headroom_dB` (`scene.receiverImpairments`). Clipping is
modeled, so lowering the headroom in the simulation shows what happens when the gain is set wrong.

## 4. Waveform: why this one

| Choice | Value | Reason |
|---|---|---|
| Pulse | LFM, 15 MHz, 5 µs, Hamming on receive | 10 m resolution; −38.9 dB peak sidelobe (worst case over fractional delays) keeps the leakage's and clutter's range sidelobes under the noise after the canceler |
| PRF | 12.5 kHz | unambiguous ±162 m/s (cars, drones) with 12 km unambiguous range: no range folding on a campus |
| Pulses | 1024 (CPI 81.9 ms) | 28.8 dB of Doppler gain sets the drone range: with 256 pulses (6 dB less) the drones' Pd in `scenarios.campus` drops from 0.29/0.48 to 0/0.19. The 0.32 m/s bins also put a 1.4 m/s walker 4 bins from the clutter. The CPI is capped at ~90 ms by the 10 Hz dwell clock |
| Receive gate | 1.6 km (213 samples) | only the first 13% of each PRI is recorded: 21 MB/s instead of 160 MB/s, and the cube fits in cache |
| Duplex | full (no blanking) | no blind range; a switched single antenna would blank 750 m |
| Clutter rejection | zero-Doppler canceler (`mti = 'mean'`) + ±0.4 m/s notch | the canceler removes the stable leakage and the clutter that stays coherent over the CPI, before the Doppler window can spread them, and keeps all 1024 pulses. In the simulation the notch alone already gives the same Pd and false alarm rate (`proc.mti = 'none'`); the canceler is cheap insurance against leakage that is stronger or less stable than modeled |
| CFAR | GOCA, range only (guard 2, 8 reference cells spaced 3 bins), Pfa 1e-7 | holds the false-alarm rate at clutter edges; range only because the Doppler neighbors of a clutter cell are clutter |

The **ambiguity function** of the LFM puts range–Doppler coupling at fd·τ/B. At 162 m/s that is
2 ns, 0.03 m: nothing. Range ambiguity is not an issue at 12 km unambiguous range. Doppler
ambiguity begins at ±162 m/s, above anything on a campus. The zero-Doppler and
range cuts are checked against MathWorks' `ambgfun` in `tests/test_crosscheck.m`.

**Blind range.** None in full duplex. The first ~26 bins (195 m) are not CFAR tested at the
start of the window (the reference cells need room), and the leakage's range sidelobes sit
there; the canceler removes them (`tests/test_campus.m`). The test checks residual leakage
≤ −45 dB.

**Timeline.** 8 beams of 12.7° over ±45°, one dwell per 100 ms slot (the CPI plus 18 ms for
the positioner to step and settle and for the DMA to flush): a scan every 0.8 s, tracks
updated every scan (track while scan). See [cpp_port.md](cpp_port.md) for the frame timeline.

## 5. Antenna and scan

An 8-element half-wavelength patch array (12.7° beam, −13 dB sidelobes, uniform taper) for
receive, split in halves for phase-comparison monopulse (slope 1.43 at boresight). The transmit
array is an identical one beside it. Mechanical scan: the pattern does not change with scan
angle, so one calibration serves all beams.

**Open issue: the positioner.** Stepping 12.7° and settling within 18 ms needs ~1000°/s of slew.
A hobby pan-tilt does ~60°/s. Choices:
- a brushless gimbal or servo stage that steps in < 20 ms (camera gimbals come close)
- a switched-beam array: an 8×8 Butler matrix with an RF switch gives 8 fixed beams that switch
  in microseconds, the SDR-friendly answer
- continuous rotation, if the beam smear (127°/s × 82 ms = 10°, most of a beamwidth) is acceptable
- a longer slot, e.g. 0.3 s, if a 2.4 s scan is acceptable

Set `sched.dwell_slot` to whatever the hardware achieves; everything downstream follows.

## 6. Clutter, wind and the scene

`scene.ground` is deliberately simple. It models constant-gamma ground clutter (γ = −15 dB) with
a Gaussian Doppler spread of 0.2 m/s (windblown foliage), 25 bright stationary discretes (5–30
dBsm), and the direct leakage with 0.2° of pulse-to-pulse phase jitter. The K-distributed sea model is
still there for maritime work (`env.sea_state`). What matters for this radar is the clutter's
power level and its Doppler width: the field measurement in
[field_validation.md](field_validation.md) test 4 measures both.

**Wind is the limit for walkers.** Clutter at a walker's range is ~18 dB stronger than the walker
in its range cell (panel 4). In calm air the foliage's Doppler spectrum (0.2 m/s rms) has fallen
below −60 dB at 1.4 m/s, and the walker stands out by 25 dB. In gusty wind (0.6 m/s rms) the
clutter's own spectrum reaches the walker's Doppler bin at about his level. The range-only CFAR
then needs him ~14 dB above it, and he is lost. In `scenarios.campus` with
`env.ground.spread_mps = 0.6`, all three walkers go from Pd 1.0 to 0, the car from 1.0 to 0.75,
and the drones (above the clutter's Doppler) barely change. Neither the canceler nor finer
Doppler resolution helps: the spread is physical. What does help:
- siting the radar to look over pavement, lawn or water rather than trees (a lower gamma)
- finer range cells, since less clutter area per cell lowers the clutter-to-walker ratio
- a clutter-map CFAR, which learns each cell's clutter level over many scans
- a wind log alongside every field run, so Pd can be read against the measured spread

## 7. What is not modeled

Multipath off the ground (lobing at low elevation; a flat-earth four-ray model exists for
sea only), the drone's micro-Doppler from its rotors, a walker's limb motion (both spread the
target in Doppler and help classification), building shadowing, phase noise of the radio's LO
(it raises the clutter's Doppler skirt), and the AD9361's own spurs and DC offset correction.
Each is a candidate for the scene once field data shows it matters.
