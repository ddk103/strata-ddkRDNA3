# Drive the display from the iGPU, leave the dGPU to compute

**Last updated: 2026-12-08.** Everything below was measured on that date on this machine; the
numbers are the fork engine's own timings, not estimates.

Measured on Windows 11, RX 7900 XTX 24 GB (gfx1100) + Ryzen 7 9700X, whose Radeon Graphics
iGPU is `gfx1036`. Model: Qwen3.8-Flash-Next (abliterated V31, 87.2 GB) on the fork engine
0.1.49.1 built for gfx1100.

## What changed

1. BIOS: `iGPU Multi-Monitor` (or `Integrated Graphics`) = **Enabled**, `Primary Display` = **IGD**.
2. The HDMI cable moved from the 7900 XTX to the motherboard's HDMI port, so the iGPU drives the desktop.
3. The engine keeps selecting the discrete card (`HIP_VISIBLE_DEVICES=1`); nothing in the run config changes.

## Update log

| Date | What changed | Result |
| --- | --- | --- |
| 2026-12-08 | Display moved from the 7900 XTX to the iGPU | free VRAM 1,673 → 1,831 MiB; cache 6,125 → 6,490 slots; decode 92.6 → 101.1 tok/s (**+9 %**) |
| 2026-12-08 | `--vram-reserve-mib` swept 2048 / 1024 / 512 | cache grows to 6,931 / 7,151 slots but decode does not; **keep 2048** (see below) |

## Numbers

| | display on the 7900 XTX | **display on the iGPU** |
| --- | ---: | ---: |
| free VRAM after everything is loaded | 1,673–1,684 MiB | **1,831 MiB** |
| expert cache slots (V31, `--expert-cache auto`) | 6,125 | **6,490** |
| decode, Qwen3.8-Flash-Next V31, median of 5 | 92.6 tok/s | **101.1 tok/s** (best 110.0) |

The engine's WDDM line does not move:

```
strata: Windows budgets 23748 of this card's 24560 MiB for this process
```

That ~812 MiB is a fixed OS/driver reserve, not the display's. What the display actually held is
the ~150 MiB that comes back above, plus the compositor time the desktop no longer takes from the
card. The cache grew by 365 slots (+6%) and decode by **+9%**, with nothing else changed.

## Things worth knowing before switching

- **Device order can change.** With no display on the discrete card, HIP may enumerate the iGPU
  first. Keep `HIP_VISIBLE_DEVICES` (or `--gpu`) pointed at the 7900 XTX and check the engine log
  names the right card.
- **The desktop still costs something.** After the move, dwm (~11% 3D) and a browser or GUI
  (~14%) run on the iGPU, and their memory traffic shares system RAM with the CPU expert path.
  On this machine the move is still a clear net win; closing heavy desktop apps before a benchmark
  removes the last of it.
- **Overclocking still works** (Adrenalin sets core/memory/voltage on the adapter, not the
  output), but a failed overclock no longer shows on screen. Keep safe-mode recovery in mind.
- **A streaming/remote helper is not the problem.** GameViewer (4 processes, one virtual display
  adapter, 68 MB VRAM, ~1% 3D) measured 102.1 tok/s running vs 104.6 tok/s stopped — inside the
  run-to-run spread of this model (92.8–104.6).

## The free VRAM is not for sale: keep `--vram-reserve-mib 2048`

After the move the engine reports 1,831 MiB free with everything loaded. It is tempting to hand
that to the expert cache by lowering `--vram-reserve-mib`. Measured 2026-12-08, four short answers
each, same prompt, same session:

| `--vram-reserve-mib` | expert cache slots | free VRAM after load | decode samples (tok/s) | median |
| ---: | ---: | ---: | --- | ---: |
| **2048 (keep)** | 6,490 | 1,831 MiB | 74.9 / 98.4 / **107.9** / **114.2** | **107.9** |
| 1024 | 6,931 (+441) | 805 MiB | 70.9 / 97.2 / 106.8 / 117.9 | 106.8 |
| 512 | 7,151 (+661) | 294 MiB | 73.7 / 102.6 / 98.3 / 105.6 | 102.6 |

The cache grows by 7–10% and decode does not move; 512 is the slowest of the three *and* leaves
294 MiB, which a long prompt's staging buffer can eat — the same shortfall behind the
`0xC0000409` crashes at `--prefill 8192` on this platform. The extra slots hold experts the router
rarely picks, so they buy nothing measurable. **Leave the reserve alone.**

## Recommendation

If the CPU has integrated graphics, drive the display from it and leave the discrete card to
compute. It costs a cable move and two BIOS settings, and on this machine it is worth about
**+9% decode** with no quality change.
