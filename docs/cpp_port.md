# C++ port: block diagram and interface control document

The radar side of RadarSim (everything that would run on the radio's host computer) is ported to
C++17 in [`cpp/`](../cpp). Each block is checked against golden vectors exported from the MATLAB
blocks by `tools/export_golden.m`, from the int16 IQ the radio delivers through to tracks.
The MATLAB code stays the reference: change it, re-export, and the C++ tests say whether the
port still agrees.

```
cmake -S cpp -B build -G Ninja          # fetches GoogleTest if it is not installed
cmake --build build
ctest --test-dir build                  # 26 tests, golden vectors in cpp/test/golden/campus
build/radarsim_replay cpp/test/golden/campus 10   # per-block timing against the 100 ms slot
```

Status: waveform design (LFM, P4, Barker13), the full signal processor, beam merge, CV and IMM
tracking with track while scan, the scheduler and the controller loop are ported and match
MATLAB. Not ported yet: staggered PRF cycling, frequency agility, the sidelobe canceler and home-on-jam
(none are used by the campus radar), and the radio driver (`SdrFrontEnd` is a documented
skeleton).

## 1. Block diagram

```mermaid
flowchart LR
  subgraph HW["Radio + positioner (FrontEnd)"]
    EX["Exciter<br/>wf.tx, PRF"] --> TX(("TX array"))
    RXS(("RX array<br/>Σ / Δ halves")) --> ADC["2 x 12-bit ADC<br/>20 MS/s, gate 213 samples"]
    POS["Positioner<br/>az step / settle"]
  end
  SCH["B1 Scheduler<br/>DwellRequest"] -->|az, mode, t0| HW
  ADC -->|"B2 IqCube<br/>2 x 1024 x 213 int16 I/Q"| CVT["B3 int16→complex"]
  CVT --> PC["B4 Pulse compression<br/>FFT 512, x H, IFFT"]
  PC --> MTI["B5 Zero-Doppler canceler"]
  MTI --> DOP["B6 Corner turn,<br/>Hamming, FFT 1024, shift"]
  DOP -->|"X_Σ, X_Δ 213 x 1024 complex"| PWR["B7 Power map,<br/>median, strobe"]
  PWR -->|P 213 x 1024| CF["B8 2-D CFAR GOCA<br/>+ local peaks"]
  CF --> BL["B9 Sidelobe blanking"]
  BL --> MEAS["B10 Range interp.,<br/>monopulse az, SNR"]
  DOP -.->|X_Δ / X_Σ| MEAS
  MEAS -->|"Detection list (~0-20)"| MRG["B11 Beam merge<br/>(per segment)"]
  MRG --> TRK["B12 Track manager<br/>IMM, TWS"]
  TRK -->|tracks| OUT["B13 Track report,<br/>display 10 Hz"]
  TRK -.->|"revisits (if not TWS)"| SCH
  ADC -.->|tap| REC["Recorder (.npy)<br/>→ MATLAB replay"]
```

The same picture in MATLAB names: `scheduler.Scheduler.makeDwell` → `frontEnd.transmitReceive` →
`sigproc.processDwell` (`rangeDoppler` = `pulseCompress` + `mtiFilter` + Doppler FFT,
`cfar2d`, `blankSidelobes`) → `SignalProcessor.process` → `sigproc.mergeBeams` →
`tracker.TrackManager.searchUpdate` / `prune`, all driven by `RadarController.runFrame`.

## 2. 10 Hz frame timeline

One dwell per 100 ms slot (`sched.dwell_slot = 0.1`): the 81.92 ms CPI, then 18 ms for the
positioner to step and settle, the radio to retune, and the last DMA buffer to flush. The
processor works one slot behind the radio. The tracker runs at the end of each search segment
(8 dwells = one scan), and the display extrapolates tracks every slot.

```
slot          k-1                 k                   k+1                 k+2
            |<----- 100 ms ---->|<----- 100 ms ---->|<----- 100 ms ---->|
radio       [ CPI k-1   ][step ][ CPI k     ][step ][ CPI k+1   ][step ]
DMA / USB      ....cube k-1....>   ....cube k....>     ....cube k+1...>
processor                 [B3-B10 k-1]        [B3-B10 k ]         [B3-B10 k+1]
tracker                    (segment end: B11-B12, < 1 ms)
display     [ tracks @ 10 Hz, extrapolated to the slot time ]
```

| Quantity | Value (campus preset) |
|---|---|
| Dwell rate | 10 Hz (slot 100 ms, CPI 81.92 ms) |
| Scan | 8 beams, 0.8 s |
| Detection latency | CPI end + transfer (~6 ms over USB 3) + processing (20–65 ms) ≈ 0.1 s after the CPI ends |
| Track latency | up to one scan (0.8 s) + processing; set `sched.beams_per_segment = 1` for per-dwell track updates |
| Processing budget | < 100 ms per dwell, both channels (pipelined one slot behind) |
| Measured (this PC, one core, GCC 13 -O3) | 61 ms double, 20 ms float (`-DRADARSIM_SINGLE=ON -DCMAKE_CXX_FLAGS=-fcx-limited-range`) |

Per-block time, one core, float build (`radarsim_replay`, both channels):

| Block | Time (ms) |
|---|---|
| B3 int16 → complex | 0.5 |
| B4 pulse compression (2 × 1024 FFT/IFFT pairs of 512) | 7.1 |
| B5 canceler | 0.7 |
| B6 corner turn + Doppler FFT (2 × 213 FFTs of 1024) | 2.7 |
| B7–B8 power + CFAR | 6.6 |
| whole chain | 20 |

An embedded ARM core is 3–5× slower. To keep margin, the port should:
- use FFTW/KissFFT/NEON instead of the built-in FFT
- run the two channels on two cores
- compute the CFAR with running sums (O(1) per cell instead of 16 adds)

## 3. Data types and conventions

| Item | C++ | Notes |
|---|---|---|
| ADC sample | `Iq16 {int16 i, q}` | 12-bit codes in 16-bit words, as the AD936x delivers |
| Processing | `real` = `double` (default) or `float` (`RADARSIM_SINGLE`) | float matches MATLAB to < 1e-3 on the map; detections identical |
| Arrays | `Array2<T>`, row-major | cube: pulses × samples (a pulse contiguous); maps: range × Doppler |
| Indices | 0-based | MATLAB bins are 1-based: `rbin_cpp = rbin_matlab - 1` |
| Doppler | fftshifted, zero Doppler at bin floor(M/2) | `wf.vel[k]` labels bin k |
| Angles | degrees, from +y (boresight) toward +x | x east, y north, radar at the origin |
| Velocity | closing velocity, positive inbound | |
| Time | seconds of radar time, double | dwell t0 = first pulse; detection t = dwell center |
| Tracker | always double | `Vec4`/`Mat4` row-major, state [x vx y vy] |

## 4. Configuration

`config.toText(p, file, hw)` writes the whole MATLAB parameter set as `key value` lines
with the same dotted names as `config.defaults`, plus the derived hardware (`hw.*`, including
the antenna calibration table). `RadarConfig::fromFile` reads it. One file configures both the
simulation and the radio, so there is nothing to keep in sync by hand.

## 5. Interface control: block by block

Sizes are for the campus preset (M = 1024 pulses, N = 213 range samples, Nfft = 512, both modes
identical). "Golden" is the file in `cpp/test/golden/campus` that the C++ test compares against.

| ID | Block | MATLAB | C++ | Input | Output | Rate | State | Golden / test |
|---|---|---|---|---|---|---|---|---|
| B0 | Configuration, waveform design | `config.build`, `config.derive`, `waveform.design` | `RadarConfig::fromFile`, `design()` | `radar.cfg` | `Waveform` per mode: tx (100 c128), ref, H (512 complex), vel (1024), sizes, psl, cfar_step | startup | none | `design_*.cfg`, `wf_*_{tx,ref,H,vel}.npy` / `Waveform.DesignMatchesMatlab` |
| B1 | Scheduler | `scheduler.Scheduler` | `Scheduler` | time, track list | `DwellRequest` {id, type, az, t0, mode, freq_offset, track_id, duration} | 10 Hz | raster position, dwell counter | `search_az.npy` / `Scheduler.SearchRasterAndDwellClockMatchMatlab` |
| B2 | Front end | `scene.Scene`, `frontend.HardwareTemplate` | `FrontEnd` (`ReplayFrontEnd`, `SdrFrontEnd`) | `DwellRequest`, `Waveform` | `IqCube`: sum, del, each 1024 × 213 `Iq16` (0.87 MB each) | 10 Hz, 21.3 MB/s | radio, positioner | `dwell<k>_{sum,del}.npy` |
| B3 | int16 → complex | (implicit) | `toComplex` | `Array2<Iq16>` | `Array2<cplx>` 1024 × 213 | 10 Hz × 2 ch | none | via B7 |
| B4 | Pulse compression | `sigproc.pulseCompress` | `pulseCompress` | 1024 × 213 complex, H (512) | 1024 × 213 complex; sample n = echo at range bin n | 2048 FFT pairs per dwell | none | via B7 |
| B5 | Clutter canceler | `sigproc.mtiFilter` ('mean') | `mtiFilter` | 1024 × 213 | 1024 × 213 (2pulse: 1023, 3pulse: 1022 rows) | 10 Hz × 2 | none | `SignalProcessor.MeanCancelerRemovesStableLeakage` |
| B6 | Doppler | `sigproc.rangeDoppler` | `dopplerProcess` | Me × 213 | X: 213 × 1024 complex, fftshifted | 426 FFTs of 1024 per dwell | none | via B7 |
| B7 | Power map, median, strobe | `sigproc.processDwell` | `SignalProcessor::process` | X_Σ, X_Δ | P 213 × 1024; median; strobe ratio and bearing; noise rise vs calibration | 10 Hz | calibration median per mode | `dwell<k>_P.npy`, `dwell<k>.cfg` / `GoldenDwell.RangeDopplerMapMatchesMatlab` |
| B8 | 2-D CFAR + local peaks | `sigproc.cfar2d`, `cfarAlpha`, `cfarWindow` | `cfar2d`, `cfarAlpha`, `cfarWindow` | P, window (L = 26, w = 0), alpha, blind, notch | (ri, di) list, noise map | 10 Hz, 164k cells/dwell | alpha per mode (startup) | `dwell<k>_cfar.npy`, `cfar_alpha.cfg` / `GoldenDwell.CfarPeaksMatchMatlab`, `Cfar.AlphaOfEveryTypeMatchesMatlab` |
| B9 | Sidelobe blanking | `sigproc.blankSidelobes` | `blankSidelobes` | peaks, P, psl, Doppler sidelobe level, margin | kept indices | 10 Hz | none | via B10 |
| B10 | Measurement | `SignalProcessor.process` | `SignalProcessor::process` | kept peaks, X_Σ, X_Δ, antenna cal | `Detection` {R, vel, snr, az, t, rbin, dbin, beam_az, dwell_id} | 10 Hz, 0–20 per dwell | antenna cal table | `dwell<k>_dets.npy` / `GoldenDwell.DetectionsMatchMatlab` |
| B11 | Beam merge | `sigproc.mergeBeams` | `mergeBeams` | detections of one segment | merged detections | 1.25 Hz (per scan) | none | `seg_raw.npy` → `seg_merged.npy` / `Merge.EverySegmentMatchesMatlab` |
| B12 | Track manager | `tracker.TrackManager` (+ `kfPredict`, `kfUpdate`, `immPredict`, `immUpdate`, `gateDistance`, `polarMeasurement`) | `TrackManager` | merged detections, beams searched | active tracks {id, x, P, t, hits, misses, confirmed, IMM state} | 1.25 Hz | track list, next id, deleted list | `seg_tracks.npy` / `TrackManager.ReplayMatchesMatlabEverySegment`; `trackingKF` cross-check in MATLAB |
| B13 | Controller | `RadarController.runFrame` | `RadarController::runFrame` | `FrontEnd` | `Frame` {dwells, search_dets, beams} | per segment | all of the above | end to end via B1-B12 |

Memory per dwell (double / float): two cubes 1.7 MB (int16), four complex working arrays
(compressed, canceled, X_Σ, X_Δ) 14 / 7 MB, the power map 1.7 / 0.9 MB. Triple buffering the input
cubes (radio writing k+1 while the processor reads k) adds 3.5 MB.

## 6. Verification

1. **Golden vectors.** `tools/export_golden.m` runs the MATLAB radar on `scenarios.campus` for
   10 s and writes the configuration, waveform design, the CFAR thresholds of every type, the
   calibration, two complete dwells (int16 IQ, power map, CFAR peaks, detections) and every
   search segment's detections, merged detections and track states (13 scans, 95 track rows).
   The tests compare:
   - integers (sizes, bins, track ids, hits, misses, confirmation) exactly
   - the power map to 1e-6 of each cell (it is stored as float32) plus 1e-12 of its peak
   - detections and track states to 1e-7–1e-8 relative
   The float build is held to 1e-3 and still produces identical detections.
2. **Independent implementations.** `tests/test_crosscheck.m` checks the MATLAB blocks against
   MathWorks' own implementations:
   - `radareqsnr` (radar equation)
   - `phased.LinearFMWaveform` (LFM pulse)
   - `phased.MatchedFilter` (matched filter)
   - `ambgfun` (ambiguity function)
   - `phased.CFARDetector2D` (CFAR thresholds and detections)
   - `shnidman` (detection theory)
   - `trackingKF` (Kalman filter)

   So the golden vectors are right, not just self-consistent.
3. **Field.** [field_validation.md](field_validation.md): loopback, corner reflector, a GPS-logged
   mover and an empty-scene false alarm count, each with a pass/fail number.

Regenerate the golden vectors after changing any MATLAB block or the campus parameters:

```matlab
addpath tools; export_golden        % then rebuild and run ctest
```

## 7. Radio integration (`SdrFrontEnd`)

`cpp/include/radarsim/frontend.hpp` lists what the driver has to do. In order:
1. Open both receive channels on a shared LO at fs = 20 MS/s, analog bandwidth ≥ 15 MHz.
2. **Fixed gains, AGC off.** The CFAR and the noise calibration assume a constant gain. Set the
   receive gain so the thermal noise sits ~0.4 LSB rms (section 3 of
   [campus_radar.md](campus_radar.md)) and the strongest return stays under ~70% of full scale.
3. Per mode, load `wf.tx` as a pulse train with period round(PRI·fs) = 1600 samples, and a
   receive gate of `wf.num_samples` = 213 samples starting at each pulse's first transmitted
   sample. Timed commands, or one TX/RX burst per CPI, both work. Sample 0 must be range 0.
   Measure the fixed TX→RX latency once with the loopback test and subtract it.
4. Per dwell: command the positioner to `dwell.az` and wait until it settles. Arm TX and RX on
   the same timestamp, collect M × N × 2 channels, and fill `IqCube`.
5. Noise calibration: the same with the PA muted (`noiseOnly`).
6. Record every cube with `saveIq16` (`.npy`). MATLAB reads it with `util.readNpy` and replays it
   through `frontend.Replay`, so field data runs through the reference implementation unchanged.

## 8. Port notes and open items

- **FFT.** `Fft` is radix-2 plus Bluestein, with no dependencies. Replace it behind the same
  interface with FFTW, KissFFT or the vendor's library on the target. The tests keep the swap honest.
- **Precision.** Float is enough: the leakage-canceled noise cells carry ~1e-4 relative
  rounding (0.0002 dB of noise rise), and detections are identical to MATLAB.
- **Threads.** Radio I/O, DSP, and tracking/display each get a thread. Cubes pass through a
  lock-free ring of three buffers, and the two channels can be split across cores in B3–B6.
- **Not ported:** staggered PRF (MATLAB cycles `waveform.mode` PRF lists per dwell), frequency
  agility, the sidelobe canceler (needs an auxiliary channel) and home-on-jam.
- **Positioner.** The 18 ms step-and-settle is the hardest real-time requirement in the system
  (see [campus_radar.md](campus_radar.md), section 5); `sched.dwell_slot` absorbs whatever the
  hardware achieves.
