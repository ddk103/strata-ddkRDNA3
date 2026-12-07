# Drive the display from the iGPU, leave the dGPU to compute

Measured on Windows 11, RX 7900 XTX 24 GB (gfx1100) + Ryzen 7 9700X, whose Radeon Graphics
iGPU is `gfx1036`. Model: Qwen3.8-Flash-Next (abliterated V31, 87.2 GB) on the fork engine
0.1.49.1 built for gfx1100.

## What was changed

1. BIOS: `iGPU Multi-Monitor` (or `Integrated Graphics`) = **Enabled**, `Primary Display` = **IGD**.
2. The HDMI cable moved from the 7900 XTX to the motherboard's HDMI port, so the iGPU drives the desktop.
3. The engine keeps selecting the discrete card (`HIP_VISIBLE_DEVICES=1`); nothing in the run config changes.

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

## Recommendation

If the CPU has integrated graphics, drive the display from it and leave the discrete card to
compute. It costs a cable move and two BIOS settings, and on this machine it is worth about
**+9% decode** with no quality change.
