# Game Bub Rev 4 hardware validation

## Scaler test 02 — 2026-12-20

Manual testing on a physical Game Bub Rev 4, using the built-in LCD and a docked HDMI display. The local Vivado 2026.1 test packages were based on [ec44c81](https://github.com/asturur/test_b_2/commit/ec44c81e3ef78ecc921057c6a2dc8b3189555d12), which contains the scaler from PR #12. They use double-buffered BRAM for display; Out Run and Run and Gun also use separate SRAM for the game renderer. HDMI remains 720×480. Tests predating subsequent changes on the integration branch are not evidence that those later changes have passed.

| Core | Framebuffer input | AR Corrected (LCD / HDMI) | Integer (LCD / HDMI) | Observations |
| --- | --- | --- | --- | --- |
| GNG | 256×224 | Pass / Pass | Pass / Pass | All scaling checks pass. |
| DD | 256×240 | Border / Border | Border / Border | Thin black bars at top and bottom in both modes; verify active video bounds. |
| CPS1 | 384×224 | Pending / Pending | Pass / Pass | Final Fight and Ghouls 'n Ghosts both boot; firmware not recorded for this test round. |
| BUBL | 256×224 | Pass / Pass | Pass / Pass | All scaling checks pass. |
| GRAD3 | 320×224 | Pass / Pass | Pass / Pass | White line at startup remains; weapon display is correct. |
| RIDERS | 320×224 | Border/content / Border/content | Pass / Pass | Title logo truncated on right; severe sprite glitches in intro, demo and gameplay, more noticeable in integer mode. |
| OUTRUN | 320×224 | Pass / Pass | Pass / Pass | Previous severe sprite corruption largely absent in tested scenes; smooth gameplay, gear switching works; LCD subjectively better than HDMI. |
| RUNGUN | 360×224 (sampled from 416×224) | Crop / Crop | Crop / Crop | Several top lines missing in both modes; severe misplaced/missing sprite parts in intro and gameplay. |

All eight cores passed the mode-switching and image size/position stability checks. Integer mode intentionally falls back to 1× for CPS1. A scaling pass does not imply full gameplay or timing validation.

### Follow-up

- Recheck CPS1 AR Corrected and record firmware version. Earlier tests had RAM errors on stock 1.1.0, whereas GemOS 1.2.6 booted both games; the new boot results do not prove a stock-firmware fix.
- Investigate DD's active video bounds and RUNGUN's top crop; determine whether the RIDERS title truncation originates in the renderer or the display path.
- Investigate RIDERS and RUNGUN sprite corruption independently of scaling, comparing the renderer/SRAM path and revisions with OUTRUN. A common cause has not been established. RUNGUN used a locally supplied JT539 checkout whose exact dependency revision was not independently verified.
- The binary/hex status overlay was seen in CPS1, BUBL, GRAD3, OUTRUN and RUNGUN. Andrea confirmed it is JTFRAME's debug system. For ordinary local hardware validation use the release configuration (RELEASE=1); the standard jtcore command in the [README](README.md) already shows --nodbg. Enable debugging intentionally when diagnosing issues.
- Keep native HDMI timing optional; validate distinct JTFRAME PLL/refresh profiles and retain a compatible fixed-refresh mode. Filtering and gamma remain separate follow-ups.

No new RTL or build behavior is proposed by this test report. Re-test on the current integration branch before asserting these results for a newer revision.
