# Toward hardware

The radar side of this repository (`RadarController`: scheduler, waveform manager, signal processor, track manager) never touches the simulated world. It sends a **dwell request** and gets back an **IQ cube**. To run it on real hardware, write a front end with the same two methods as `scene.Scene`:

```matlab
cube = fe.transmitReceive(dwell, wf)   % transmit the dwell, return the digitized channels
cube = fe.noiseOnly(dwell, wf)         % transmitter off: noise floor reference for the mode
```

[`+frontend/HardwareTemplate.m`](../+frontend/HardwareTemplate.m) is a commented skeleton of such a class. [`+frontend/Replay.m`](../+frontend/Replay.m) is a working one that plays back recorded cubes.

The concrete hardware this project is heading for is the campus SDR radar. Three documents cover it:
- [campus_radar.md](campus_radar.md): the design from the radio's limits
- [cpp_port.md](cpp_port.md): the C++ radar side and its `SdrFrontEnd` driver skeleton
- [field_validation.md](field_validation.md): the tests that will show it works

The general notes below still apply.

## What each parameter means on hardware

| Simulator | Hardware |
|---|---|
| `radar.fs` | complex ADC/DAC sample rate. It is also the receiver noise bandwidth the CFAR assumes. |
| `radar.fc`, `dwell.freq_offset` | LO / center frequency, plus a per-dwell offset when frequency agility is on |
| `wf.tx` (from `waveform.design`) | DAC samples of one pulse at unit amplitude. `waveform.export` writes the pulse, one PRI or a whole dwell as int16/float32 I/Q. |
| `mode.PRF`, `mode.pulses` | trigger timing: `pulses` pulses at `PRF`, receive window of `wf.num_samples` samples per PRI |
| `dwell.az` | beam pointing (mechanical, phased-array steering, or ignored for a fixed beam) |
| `radar.beamwidth`, `radar.km` | measured antenna beamwidth and monopulse slope. The processor converts Δ/Σ to angle with these. |
| `radar.sidelobe_dB`, `radar.G_dB`, `Pt`, `NF_dB`, `loss_dB` | used only by the scene, plus the SNR printout. The radar side does not need them. |
| `cube.sum`, `cube.del`, `cube.aux` | receiver channels: sum, azimuth difference, optional omni auxiliary |
| `proc.*`, `track.*`, `sched.*` | unchanged; they are the radar's own software |

## Calibrations a real front end needs

1. **Range zero.** Receive sample 1 must line up with the start of the transmitted pulse. Measure the fixed trigger-to-ADC delay with a cabled loopback (TX → attenuator → RX) or a corner reflector at a known range, then shift it out.
2. **Noise normalization.** The CFAR thresholds and SNR estimates assume unit noise power per sample. Capture a noise-only dwell (transmitter off or input terminated) and divide by its rms. `HardwareTemplate.calibrateNoise` does this. The processor's own `calibrate` step then sets the noise-floor reference for each mode.
3. **Monopulse.** The amplitude and phase of Δ relative to Σ must be matched across the band, and the slope `km` measured: scan the beam across a boresight source or reflector and fit real(Δ/Σ) against the offset angle.
4. **Auxiliary channel** (sidelobe canceler only). It must be phase-coherent with the main channels. The canceler estimates its own weight each dwell, so no gain matching is needed.
5. **Transmit leakage.** The processor ignores samples during transmit (`wf.tau`) and the CFAR excludes the blind zone. Strong leakage that extends past the pulse needs extra blanking.

## Simulating an imperfect receiver

Before building, the scene can model the receiver's imperfections. They are all off by default and the signal processor does not correct any of them:

| Parameter | Models |
|---|---|
| `radar.adc_bits`, `radar.adc_headroom_dB` | ADC quantization and clipping (full scale relative to the noise rms of one I/Q component) |
| `radar.iq_gain_imbalance_dB`, `radar.iq_phase_imbalance_deg` | I/Q mismatch: a mirror-image response at about (ε² + φ²)/4 below the signal |
| `radar.dc_offset_dB` | DC offset relative to the noise per sample |
| `radar.mono_gain_error_dB`, `radar.mono_phase_error_deg` | Σ/Δ channel mismatch: scales the monopulse angle by about the gain error times cos(phase error) |

`examples/receiver_impairments.m` runs the sea clutter scenario through each one and reports targets held, false alarms and track accuracy. That turns into a requirement: for example, how many ADC bits and how much headroom the near-range clutter needs.

## Timing budget

A dwell lasts `pulses / PRF`, which is 6.4 ms for the default modes. In MATLAB on a laptop, the signal processor takes about 7 ms per dwell with CA-CFAR and 15 ms with OS-CFAR. That is close to but not quite real time.

The numeric core of the processor, `sigproc.processDwell` (pulse compression, MTI, Doppler FFT, CFAR, sidelobe blanking, interpolation, monopulse), is written so that MATLAB Coder can compile it:

- `tools/build_mex.m` builds a MEX and checks it against the MATLAB code on a real dwell. `test_sigproc/testCompiledCoreMatchesMatlab` repeats the check for every CFAR type.
- `tools/build_mex('lib')` writes portable C sources and a static library (`codegen/lib/processDwell`) for an embedded processor.

On a desktop the generated C is slower than MATLAB itself (0.8× with CA, 0.2× with OS-CFAR), because MATLAB's FFT, `conv2` and `sort` use tuned libraries. The C build is therefore a portability and verification step, not a desktop speed-up. On an embedded target, link an optimized FFT (FFTW or a vendor DSP library) through Coder's FFT callback, or put the FFTs and CFAR in an FPGA, and keep the scheduler and tracker in software.

## A sensible path

1. **Loopback.** Cable TX to RX through an attenuator and a delay line (or use the SDR's internal loopback). Expect a detection at the delay-line range with zero Doppler.
2. **Record, then process offline.** Capture cubes in the format above and save them as `frontend.Recorder` does: a cell array `cubes`, one struct per dwell. Then run them through `frontend.Replay` and the unchanged radar. Everything is reproducible and can be debugged step by step.
3. **Static then moving targets.** Use a corner reflector at a known range for range and angle calibration, then a moving target to check Doppler and the tracker.
4. **Close the loop.** Let the scheduler steer live: track revisits at predicted azimuths, adaptive revisits, frequency agility.

## Regulatory note

Radiating RF requires a license or must stay within the rules for the band you use. The default 3 GHz carrier is a radar band. Start with cabled loopback tests, and only radiate at low power in a band you are allowed to use, such as an ISM band on an amateur or experimental license as applicable.
