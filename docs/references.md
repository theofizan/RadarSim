# References

Function help headers cite these by key, e.g. `Ref: [Rohling83]`. The **Used in** column says where each one is used in the code.

## Textbooks

| Key | Reference | Used in |
|---|---|---|
| **[Richards14]** | M. A. Richards, *Fundamentals of Radar Signal Processing*, 2nd ed. McGraw-Hill, 2014. | Pulse compression, Doppler processing, windows, CFAR, detection (`+sigproc`) |
| **[POMR10]** | M. A. Richards, J. A. Scheer, W. A. Holm (eds.), *Principles of Modern Radar: Basic Principles*. SciTech, 2010. | Radar range equation, clutter, CFAR, tracking overview |
| **[Skolnik08]** | M. I. Skolnik (ed.), *Radar Handbook*, 3rd ed. McGraw-Hill, 2008. | General: MTI, pulse Doppler, sea clutter (ch. 15), ECCM (ch. 24) |
| **[Levanon04]** | N. Levanon, E. Mozeson, *Radar Signals*. Wiley, 2004. | LFM, Barker and P4 codes, matched filter sidelobes (`+waveform`) |
| **[Ward13]** | K. D. Ward, R. J. A. Tough, S. Watts, *Sea Clutter: Scattering, the K Distribution and Radar Performance*, 2nd ed. IET, 2013. | K distributed clutter, compound Gaussian model, empirical K shape (`+scene/+sea`) |
| **[Nathanson91]** | F. E. Nathanson, *Radar Design Principles*, 2nd ed. McGraw-Hill, 1991. | Sea clutter Doppler spread and mean velocity (`scene.sea.setup`) |
| **[BarShalom01]** | Y. Bar-Shalom, X. R. Li, T. Kirubarajan, *Estimation with Applications to Tracking and Navigation*. Wiley, 2001. | Constant velocity model, white acceleration noise, Kalman filter, chi-square gating (`+tracker`) |
| **[Blackman99]** | S. Blackman, R. Popoli, *Design and Analysis of Modern Tracking Systems*. Artech House, 1999. | Track initiation/confirmation/deletion logic, search-and-track scheduling |
| **[Sherman11]** | S. M. Sherman, D. K. Barton, *Monopulse Principles and Techniques*, 2nd ed. Artech House, 2011. | Amplitude comparison monopulse, angle accuracy (`sigproc.SignalProcessor`, `tracker.azimuthSigma`) |
| **[Blake80]** | L. V. Blake, *Radar Range-Performance Analysis*. Lexington Books, 1980. | Link budget, noise temperature, multipath propagation factor |
| **[Schleher99]** | D. C. Schleher, *Electronic Warfare in the Information Age*. Artech House, 1999. | Noise jamming, burn-through, SSJ/SOJ geometry, ECCM |

## Papers

| Key | Reference | Used in |
|---|---|---|
| **[Finn68]** | H. M. Finn, R. S. Johnson, "Adaptive detection mode with threshold control as a function of spatially sampled clutter-level estimates," *RCA Review*, vol. 29, pp. 414–464, 1968. | Cell averaging CFAR (`sigproc.cfar2d`, `sigproc.cfarAlpha`) |
| **[Hansen80]** | V. G. Hansen, J. H. Sawyers, "Detectability loss due to 'greatest of' selection in a cell-averaging CFAR," *IEEE Trans. Aerosp. Electron. Syst.*, vol. AES-16, no. 1, pp. 115–118, 1980. | GOCA-CFAR |
| **[Trunk78]** | G. V. Trunk, "Range resolution of targets using automatic detectors," *IEEE Trans. Aerosp. Electron. Syst.*, vol. AES-14, no. 5, pp. 750–755, 1978. | SOCA-CFAR |
| **[Rohling83]** | H. Rohling, "Radar CFAR thresholding in clutter and multiple target situations," *IEEE Trans. Aerosp. Electron. Syst.*, vol. AES-19, no. 4, pp. 608–621, 1983. | Ordered statistic CFAR (`sigproc.osNoise`) |
| **[Gandhi88]** | P. P. Gandhi, S. A. Kassam, "Analysis of CFAR processors in nonhomogeneous background," *IEEE Trans. Aerosp. Electron. Syst.*, vol. 24, no. 4, pp. 427–445, 1988. | Closed-form Pfa of GO/SO/OS-CFAR (`sigproc.cfarAlpha`) |
| **[GregersHansen12]** | V. Gregers-Hansen, R. Mital, "An improved empirical model for radar sea clutter reflectivity," *IEEE Trans. Aerosp. Electron. Syst.*, vol. 48, no. 4, pp. 3512–3524, 2012. | NRL sigma0 model (`scene.sea.sigma0`) |
| **[Horst78]** | M. M. Horst, F. B. Dyer, M. T. Tuley, "Radar sea clutter model," *Proc. IEEE AP-S/URSI Int. Symp. on Antennas and Propagation*, 1978. | GIT sigma0 model, sea state to wind/wave height (`scene.sea.sigma0`, `scene.sea.setup`) |
| **[Pierson64]** | W. J. Pierson, L. Moskowitz, "A proposed spectral form for fully developed wind seas based on the similarity theory of S. A. Kitaigorodskii," *J. Geophys. Res.*, vol. 69, no. 24, pp. 5181–5190, 1964. | Peak wavelength of the clutter texture (`scene.sea.setup`) |
| **[Ament53]** | W. S. Ament, "Toward a theory of reflection by a rough surface," *Proc. IRE*, vol. 41, no. 1, pp. 142–146, 1953. | Rough surface reflection factor (`scene.sea.pathFactor`) |
| **[Swerling60]** | P. Swerling, "Probability of detection for fluctuating targets," *IRE Trans. Inf. Theory*, vol. IT-6, no. 2, pp. 269–308, 1960. | RCS fluctuation models (`scene.Scene`) |
| **[Applebaum76]** | S. P. Applebaum, "Adaptive arrays," *IEEE Trans. Antennas Propag.*, vol. AP-24, no. 5, pp. 585–598, 1976. | Sidelobe canceller (`sigproc.sidelobeCanceller`) |
| **[Lewis82]** | B. L. Lewis, F. F. Kretschmer, "Linear frequency modulation derived polyphase pulse compression codes," *IEEE Trans. Aerosp. Electron. Syst.*, vol. AES-18, no. 5, pp. 637–641, 1982. | P4 code (`waveform.codePhase`) |

## Notes on the models

- **Link budget.** `config.derive` uses the standard radar equation [Skolnik08, POMR10]. The receiver noise bandwidth is taken to be the complex sample rate, so the noise is unit power per ADC sample.
- **Sea clutter.** The clutter is compound Gaussian: a gamma texture times complex Gaussian speckle, which gives K distributed amplitude [Ward13]. The texture is mapped from a Gaussian wave field through the CDFs, which is a simulation choice rather than a published method. The shape parameter uses Ward's empirical formula [Ward13, ch. 4]. Reflectivity comes from NRL [GregersHansen12] or GIT [Horst78]. The speckle has a Gaussian Doppler spectrum [Nathanson91].
- **CFAR on correlated cells.** The matched filter and the Doppler window correlate neighbouring cells. The simulator handles this in two ways: range reference cells are spaced `wf.cfar_step` bins apart, and GO/SO-CFAR uses an effective number of independent Doppler cells. This is an engineering approximation, so check the actual Pfa with `examples/cfar_pfa_test.m`.
