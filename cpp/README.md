# RadarSim C++ port

The radar side of RadarSim in C++17. It covers:
- waveform design
- the signal processor (int16 IQ through to detections)
- beam merge
- CV and IMM tracking with track while scan
- the scheduler and the controller loop

Every block is tested against golden vectors written by the MATLAB reference
(`tools/export_golden.m`). The full description, with block diagram, interface control table and
10 Hz timeline, is in [../docs/cpp_port.md](../docs/cpp_port.md).

```
cmake -S . -B build -G Ninja          # GoogleTest is fetched if not installed
cmake --build build
ctest --test-dir build                # 26 tests against test/golden/campus
build/radarsim_replay test/golden/campus 10
```

Options: `-DRADARSIM_SINGLE=ON` for float signal processing (embedded targets),
`-DRADARSIM_BUILD_TESTS=OFF`, `-DRADARSIM_GOLDEN_DIR=<dir>` for another export.

| Path | |
|---|---|
| `include/radarsim/types.hpp` | IQ cube, dwell request, detection, track; conventions |
| `include/radarsim/config.hpp` | `RadarConfig` from the `config.toText` file |
| `include/radarsim/waveform.hpp` | `design()`: pulse, matched filter, sizes |
| `include/radarsim/fft.hpp` | radix-2 + Bluestein FFT (replace with FFTW/vendor FFT on the target) |
| `include/radarsim/cfar.hpp` | window, threshold multiplier, 2-D CFAR |
| `include/radarsim/signal_processor.hpp` | block functions and `SignalProcessor`, `mergeBeams` |
| `include/radarsim/tracker.hpp` | Kalman, IMM, `TrackManager` |
| `include/radarsim/scheduler.hpp` | search raster, dwell clock, revisits |
| `include/radarsim/frontend.hpp` | `FrontEnd` interface, `ReplayFrontEnd`, `SdrFrontEnd` skeleton |
| `include/radarsim/controller.hpp` | `RadarController::runFrame` |
| `include/radarsim/npy.hpp` | `.npy` I/O for golden vectors and recordings |
| `test/` | GoogleTest suites and `golden/campus` |
| `apps/radarsim_replay.cpp` | runs recorded dwells and times each block |
