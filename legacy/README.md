# Legacy monolith

`radar_sim.m` is the original single-file simulator. The modular code in the repository root was split out of it. It is kept here for reference and for comparing results.

- `radar_sim.m`: search-and-track simulation. Options are at the top, or come from a `cfg` struct in the workspace.
- `sea_state_sweep.m`, `jamming_sweep.m`: the original parameter sweeps. Their modular versions are in `examples/`.
- `sea_search_console.html`: a browser operator-console mock-up.
- `sweep_results/`, `jam_results/`: figures produced by the original sweeps.

The modular version keeps the same models. These are the differences:

- SNR comes from a link budget (`radar.Pt`, `G_dB`, `NF_dB`, `loss_dB`), tuned to the same −5 dB per sample for 1 m² at 20 km.
- c = 299 792 458 m/s instead of 3e8.
- Waveforms are per-mode (search and track can differ), and each mode has its own PRF and pulse count.
- The CFAR threshold uses each mode's actual pulse count. The original always used 32.
- The sidelobe canceller runs in the signal processor on the auxiliary channel. It is no longer folded into the scene.
- Several jammers can be present at once, and jammer power is given as ERP (or J/N at 20 km).
- The random number draws happen in a different order, so individual runs differ but the statistics match.
