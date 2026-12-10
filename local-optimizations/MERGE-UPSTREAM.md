# Merging this machine's optimizations onto the latest Strata (2026-12-06)

## What "latest" was

`upstream/main` = **`f60fcb31`** ("Merge v0.2.28 (e654c31512) into main"), one commit past the
`067c61cd` this tree's Qwen4 work started from. The tree is `E:\Strata\src\upstream-0226`
(git worktree, detached at `f60fcb31`).

Our only source change against it is the one-liner in `engine/src/kernels/cuda/qsa_select.cu`
(`STRATA_SELECT_FORCE11`, see README.md). It carries over cleanly; everything else this machine relies on is
either upstream already (`PF_FUSED`, `QSA_ROWS`, `MMQ_TAB`, Q5_0 MMQ) or a build option
(`-DSTRATA_GEOMETRY=<flash_next|q4_lite>`, `-DSTRATA_NATIVE_EXPERTS=ON`).

New in this upstream version and relevant here: the discrete-RDNA3 exact list gained `STRATA_PLE_BATCH=1`
(it was `0` in our profiles) and Windows gains `STRATA_VERIFY_ASYNC_LAUNCH` / `GPU_ENABLE_PAL_SDMA`.

## Two binaries from the one tree

| build dir | geometry | model |
|---|---|---|
| `E:\Strata\build-new-v31` | flash_next (default) | Qwen3.8-Flash-Next V31 pack |
| `E:\Strata\build-new-q4` | q4_lite | Qwen4-35B-A3B UD-Q4_K_M |

Both were built with `build-rdna3-optimized.cmd`'s options plus `-DSTRATA_GEOMETRY` /
`-DSTRATA_NATIVE_EXPERTS=ON`; both link and run.

## Result

| model | engine | decode | note |
|---|---|---:|---|
| **Qwen4-35B-A3B Q4_K_M** | `build-new-q4` (latest + FORCE11) | **140 tok/s** direct, 105 HTTP | best measured; the older `build-q4main` gave 128–135 |
| Qwen4-35B-A3B Q4_K_M | `build-q4main` | 128–135 | previous tree |
| **V31 (Qwen3.8-Flash-Next)** | `build-new-v31` (latest) | **20–27 tok/s** | loads and answers, but 3x slower than the fork |
| V31 | `fork-1010-fuse` (0.1.49.1 fork) | 90–96 | production today |

## Why V31 does not move to the latest tree

It loads — `--pack <pack> --native <v31 gguf> --ple-gguf <v31 gguf> --expert-cache auto --kv int8
--kv-resident 20480 --ple-io mmap --spec 4 --prefill 8192` — and the pack rebuilt with the 0.1.74 packer
(`E:\Models\packs\v31-up174`, dense 1.4 GiB, `native_experts.txt` n_expert 512 exactly as before) matches the
model's own `qwen4exp.expert_count = 512`. What does not match is the expert path at runtime:

```
verify window   ... CPU experts 6.08 distinct / 8.56 routed per layer
                (the fork runs the same profile at 2-4)
prefill 4 tokens in 3.9 s; experts streamed 460 (97 by DMA, host 86.8 ms)
```

With the trained profile pre-filled (6,744 slots) it still streams nearly every expert on the prompt path and
serves ~6 experts per layer from the CPU. The fork reaches 90 tok/s on the same weights, pack and profile, so the
difference is the fork's RDNA3 kernels and its expert-cache path (`STRATA_GR_RDNA`, `GR_RDNA_Q8`, `PF_GEMM`,
`RDNA_MMVQ_WAVE`, `WAIT_FUSE`, `COMBINE_CPU`, … — ~50 switches its profile sets), not the geometry or the pack.

Porting those into the current engine is a kernel-level merge (the fork is a different lineage of 0.1.49.1 with
its own HIP kernels), estimated in weeks, with the same bit-exactness burden this repository already documents.

## Decision taken

Dual engine, one model resident at a time (24 GiB):

* **V31 on the fork** — 90–96 tok/s decode, 512K context, abliterated. Production default.
* **Qwen4 on the latest tree** — 140 tok/s decode, ~1.7–3.8k tok/s prefill, 131K context, official UD-Q4_K_M.

`switch-model.ps1` in this directory starts either and stops the other; `fork-q4-8092.json` now points at
`build-new-q4`.

## Update (2026-12-06 05:40): V31 is migrated, and it is faster

The 20-27 tok/s above was measured right after a morning of loading 100+ GB of other models, so the 87 GB V31
GGUF was cold and every expert miss went to disk. Re-measured back to back, same prompt, same protocol
(`req-v31t.json` over HTTP, 8-12 requests each, medians):

| engine | decode |
|---|---:|
| fork `fork-1010-fuse` (0.1.49.1) | 49.9 tok/s |
| **`build-new-v31` (f60fcb31 + FORCE11)** | **64.3 tok/s (+29 %)** |

The direct (non-HTTP) 512-token run agrees they are in the same class: 40.8 (fork) vs 39.2 (new), with the new
engine holding a higher cache hit rate (87 % vs 82 %). The earlier "90-96 tok/s" for the fork was a warm-cache
figure from a long-running service, not a like-for-like measurement.

**Production now runs `strata 0.1.74` (f60fcb31) for both models:**

| profile | engine | decode |
|---|---|---:|
| `fork-8090.json` (V31, 524K context, abliterated, vision) | `build-new-v31` | 64.3 tok/s |
| `fork-q4-8092.json` (Qwen4-35B-A3B Q4_K_M, 131K) | `build-new-q4` | 105-140 tok/s |

What the migration needed beyond the exe swap: `--native <v31 gguf>` and `--ple-gguf <v31 gguf>` (0.1.74 reads the
PLE from the GGUF shard, not from the pack), the pack rebuilt with the 0.1.74 packer (`v31-up174`, 1.4 GiB dense,
`native_experts.txt` unchanged at n_expert 512), and the fork-only arguments dropped (`--grammar` is unknown;
`--mtp*`, `--mtp-window`, `--pcie-frac`, `--adapt-*`, `--pool-workers`, `--prefill auto` together trip a HIP
"cannot find symbol" crash, so the migrated profile uses the minimal flag set that is proven to run).
Belt and braces: `fork-8090.json.bak-before-up174-20261206` is the pre-migration profile and
`fork-1010-fuse\strata.exe` is still on disk.

## Update 2 (2026-12-06 14:10): what actually dragged, and the fix

The drop from the morning's 90+ to 52-63 was **not** the engine. Two things:

1. **MTP was dropped in the migration** (its `--mtp*` flags were removed with the fork-only set). Without the drafter
   the engine gets 1.76 tokens per window instead of ~3.0, so the same window cost yields half the tok/s. With
   `--mtp E:\Models\mtp-heretic-rt` back in the profile it is 79 tok/s median (one request measured 282 tokens in
   3042 ms = 92.7 tok/s), against 52.3 for the fork under the same protocol.
2. **`--prefill 8192` crashes the engine in generate mode on Windows HIP** (the engine warns:
   "prompt chunks of 8192 tokens or more crashed the engine on Windows HIP ... commit charge jumped ~70 GB,
   exit code 0xC0000409, #1630; 7500 and below were stable"). That is the exit code seen when testing `--mtp`
   directly; in `serve` mode the same flags run, which is why the profile works and the one-shot `strata`
   invocation does not. **The profile uses `--prefill 4096`.**

| profile | decode (same protocol) |
|---|---:|
| fork 0.1.49.1, its own profile | 52.3 tok/s |
| **0.1.74, migrated profile (with MTP, prefill 4096)** | **79.4 tok/s median, 92.7 best request** |
| 0.1.74, no MTP | 62.8 tok/s |

## Final decision (2026-12-06 15:45): production stays on the 0.1.49.1 fork

V31 was migrated, kept and measured against the fork under the same protocol and the same 300K-token prompt
(prompt compression off, `lc-300k-c.json`):

| metric | **fork 0.1.49.1, frozen profile** | 0.1.74, migrated profile |
|---|---:|---:|
| **300K prefill** | **2,651 tok/s** | 2,110 tok/s |
| **300K decode** | **72.9 tok/s** | 41.5 tok/s |
| short-request decode (p50 of 10) | **89.4 tok/s** | 81.5 tok/s (best 88.7) |
| expert cache | 6,125 slots / 13.98 GiB | 6,376 slots / 14.55 GiB |
| prefill chunk | auto (28,416) | auto (28,416) or 4,096 |

The fork wins on every long-context figure, and the migrated engine's expert cache is 2 GiB smaller (14.55 vs
16.19 GiB on the fork at its best), which is what costs it the 28K-chunk prefill. The migration is therefore
rolled back: `fork-8090.json` = `fork-8090-frozen-20261206.json`, exe `fork-1010-fuse\strata.exe`.

Qwen4 keeps the 0.1.74 engine (`build-new-q4`, 105-140 tok/s) — that is the one case where the new tree is
strictly better, and it is a different geometry, so both binaries stay on disk.

## Two-engine split (2026-12-06, final)

| model | engine | decode |
|---|---|---:|
| V31 | `fork-1010-fuse\strata.exe` (0.1.49.1, frozen profile) | 92.6 tok/s p50 |
| Qwen4-35B-A3B | `build-new-q4\strata.exe` (0.1.74, q4_lite) | 140 tok/s |

Measured decode-timing breakdown of the 0.1.74 V31 profile against the fork, same prompt and sidecar:

| | fork | 0.1.74 |
|---|---:|---:|
| window | 28.08 ms | 49.18 ms |
| verify | 24.28 | 24.75 |
| **draft** | **2.83 ms** | **24.09 ms** |

The whole gap is the MTP draft on the critical path (serve-mode `--draft auto` keeps both drafters current;
`--draft mtp` halves it to 4.35 ms but the fork is still twice as fast end to end). Porting that scheduling from
`src/core/mtp.cpp` is the only way to run V31 on 0.1.74 at fork speed; it is a 3-5 day job and consolidates the
engine, it does not make anything faster.

### Backporting Qwen4 into the fork: tried, and where it stops

`geometry.hpp`'s `ModelGeometry` has exactly the same 25 fields in both trees, so a `-DSTRATA_GEOMETRY_Q4=ON`
switch with the q4_lite values (40 layers, 256 experts, FFN 512, hc_lr 256, n_mtp_layers 1) configures and
compiles most of the tree. The restated shape constants in the kernels (`constexpr int H = 2560;` followed by
`static_assert(H == kCompiledGeometry.n_embd)`) were pointed at the geometry in twelve files. It stops in
`src/kernels/cuda/fused_gr.cu`, whose tiling is tuned to Flash-Next's dimensions: `static_assert(LR / 8 - 32 == 8)`
gives 0 at hc_lr 256, `UPC * HC * 2 == THREADS` and `N % H_TILE == 0` fail too. Those are new tile parameters for
the gfx11 GR kernels, i.e. kernel work, not constants. Reverted; two engines stay.

## Qwen4 decode kernel: already tuned on RDNA3 upstream (2026-12-06)

The 4-token window spends 11.27 ms of its 16.00 ms in the MoE verify.  Everything reachable without rewriting the
kernel was measured:

| knob | values tried | decode |
|---|---|---:|
| `--draft` | auto / **mtp** | 116 -> **126** |
| `--spec` | 4 / 5 / 6 | 4 best |
| `--spec-min-p` | 0.5 / 0.3 / 0.2 / 0.15 | 0.5 best (lower drops acceptance 68% -> 46%) |
| `--mtp-hnorm` | pooled / stream | 69% vs 68%, noise |
| `STRATA_Q4_MOE_TC[_MIN_N]` | 1 / 4 / 1 | no change (the grouped tensor-core kernels are for prefill batches) |
| `Q4_FUSED_BLK` | 2 / 4 / 8 / 16 | no change |

`q4_moe.cu`'s own notes record the RDNA3 tuning: `Q4_SB_UNROLL` 2 is the R9700's best (87.1 tok/s at 2, 83.9 at 8,
4 rows per warp 86.3), so `kRB=2` / `unroll=2` already are the tuned values for this architecture, and the gfx11
matrix-core defaults are on (the banner lists 11 switches).  A faster decode needs a different algorithm
(persistent multi-layer MoE, or 4-bit weights staged in shared memory across the window's 32 pairs), not another
parameter: 32 pairs x 40 layers x 1.77 MB is 2.27 GB of weight traffic per window, which at the measured 11.27 ms
is ~200 GB/s of the card's 960 GB/s.

## Qwen4: 125 -> 148 tok/s (2026-12-07)

Three changes, each measured on its own, all on the 7900 XTX with the 0.1.74 q4_lite build:

| change | effect |
|---|---|
| `--draft mtp --mtp-window 4096 --spec 4 --spec-min-p 0.35 --lookup-chain 4` | 116 -> 126 |
| the chain-tuned MTP layer from [issue #8431](https://github.com/Niko1221/Strata/issues/8431) (zjj1993/Qwen4-35B-A3B-MTP-ChainTuned, a drop-in `--mtp` directory) | 121.9 -> 133.6 (+9.6 %, the same gain its author measured on a 3090 Ti) |
| **UD-Q4_K_S** instead of UD-Q4_K_M: the trunk view is 20.55 GB against 21.49, so the expert cache grows 8,104 -> 8,977 slots | **133.6 -> 147.6** (max 154.4) |

Build for Q4_K_S (the published file uses llama.cpp's merged tensors, so it needs the trunk view first):

    python tools/qwen4_split_gguf.py --gguf Qwen4-35B-A3B-UD-Q4_K_S-00001-of-00002.gguf --out trunk40-ks.gguf
    python tools/iq_pack.py --gguf trunk40-ks.gguf --out pack-ks --compat-bf16

Profile: `fork-q4-8092-ks.json` (pack-ks, trunk40-ks.gguf, the K_S shard 2 as --ple-gguf).
UD-IQ4_XS does not work: iq_pack.py rejects its `token_embd.weight` ("unsupported or truncated tensor"), so the
Q4_K_S path is the smallest one that packs.

### Lookup tuning that did not help (2026-12-07)

| setting | result |
|---|---|
| `--lookup-chain 4` (default windows) | **150.6 tok/s median, 153.6 best** over six 300-token requests |
| `--lookup-chain 4 --lookup-max-t 16` | 145.7 - no gain |
| `--lookup-chain 6` (with or without `--lookup-max-t 16`) | the engine dies with 0xC0000405; the server reports "the engine stopped unexpectedly" and restarts it on the next request |

So the profile keeps `--lookup-chain 4` and the default window (12).
