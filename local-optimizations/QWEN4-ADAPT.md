# Qwen4-35B-A3B on the same engine tree (q4_lite geometry)

The engine is geometry-parameterised at compile time (`-DSTRATA_GEOMETRY=<name>`): `flash_next` is the
Qwen3.8-Flash-Next shape the V31 pack uses, `q4_lite` is Qwen4-35B-A3B. One source tree, two binaries, one model
at a time in 24 GiB of VRAM. `switch-model.ps1` starts either and stops the other.

## Result on this machine (RX 7900 XTX 24 GB, gfx1100, Windows)

| metric | Qwen4-35B-A3B UD-Q4_K_M | Qwen3.8-Flash-Next V31 (for scale) |
|---|---:|---:|
| decode, 256 tokens, MTP K=4 | **128–135 tok/s** | 90–96 tok/s |
| prefill, 8K prompt | **3,774–3,812 tok/s** | 2,583 tok/s (300K) |
| Weights on the card | ~20 GiB (expert cache 11.8 GiB) | ~65 GiB streamed |
| Context | 131,072 (`--kv int8 --kv-resident 20480`) | 524,288 |

## What it took (each item measured, in order of size)

1. **The engine, not the model.** The standalone `strata-q4-lite.exe` (the published Qwen4 engine) runs the same
   weights at 26 tok/s. The **main `strata` binary built with `-DSTRATA_GEOMETRY=q4_lite`** runs them at 128+.
   It also needs **`-DSTRATA_NATIVE_EXPERTS=ON`**; without it the expert tensors are not served natively.
2. **Put the weights on NVMe.** On a 16 TB SATA HDD the prefill was 21.7 tok/s (2,047 tokens in 94 s). The same
   run on NVMe: 2,491 tok/s — a factor of 115. This is the expert/DMA read path, not the GPU.
3. **`STRATA_HIPBLASLT_TUNING` must match the hipBLASLt runtime.** With the bundled 100500 table against runtime
   100401 the engine prints `hipBLASLt version mismatch: file=100500 runtime=100401; using hipBLASEx` and decode
   halves (22.3 → 49.6 tok/s when the 100401 table is used).
4. **`STRATA_SELECT_FORCE11=1`** (this tree's local switch, see README): 68–82 → 131–133 tok/s on Qwen4.
5. **The MTP sidecar.** `mtp_qwen4_rt.py --gguf mtp-Qwen4-35B-A3B-Q8_0.gguf --out mtp/rt`, then
   `--mtp mtp/rt --spec 4 --spec-min-p 0.5`: draft acceptance 0.87 and 3.3 tokens per round, vs 1.0 without it.
6. **`--prefill 8192`** instead of 4096: 2,775 → 3,774 tok/s on an 8K prompt (one chunk instead of two).
   `--prefill 16384` is *worse* (1,423 tok/s): the chunk stops fitting and the streaming dominates.

## Files

| file | what it is |
|---|---|
| `fork-q4-8092.json` | the Terminal/server profile that produced the numbers above |
| `switch-model.ps1` | `-Model v31\|qwen4`, `-Status`; stops the other engine first |
| `gfx1100-hipblaslt-100401.txt` | the tuning table that matches this machine's hipBLASLt runtime |

Build (the two Windows details from upstream `docs/QWEN4_35B.md` are `-DHIP_PLATFORM=amd` and the device-library
path in `CMAKE_C_FLAGS`/`CMAKE_CXX_FLAGS`; `build-rdna3-optimized.cmd` in this directory is the V31 recipe, add
`-DSTRATA_GEOMETRY=q4_lite -DSTRATA_NATIVE_EXPERTS=ON` for Qwen4):

```
cmake -G Ninja -DSTRATA_ENABLE_HIP=ON -DSTRATA_GEOMETRY=q4_lite -DSTRATA_NATIVE_EXPERTS=ON \
      -DGPU_TARGETS=gfx1100 ... && cmake --build <dir> --target strata -j 12
```

Model conversion (all three tools are in the Terminal/ctrl tree):

```
python tools/qwen4_split_gguf.py --gguf Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf --out trunk40.gguf
python tools/iq_pack.py --gguf trunk40.gguf --out pack-trunk40 --compat-bf16
python tools/make_profile.py --no-base --n-layer 40 --n-expert 256 --out expert-profile-q4.bin
python tools/mtp_qwen4_rt.py --gguf mtp-Qwen4-35B-A3B-Q8_0.gguf --out mtp/rt
```

Two things the conversion needs that the shipped tools did not do out of the box in this tree:

* `strata_tokenizer.py` must be the 0.1.74 one (it knows the `qwen4` pre-tokenizer rule); the 0.2.19 copy raises
  `UnknownPreTokenizer: ... ('qwen4')` and the pack build stops at the tokenizer step.
* The Qwen4 chat template carries Transformers' `{% generation %}` markers, which plain Jinja2 rejects
  (`TemplateSyntaxError: Encountered unknown tag 'generation'`). `serve/frontend.py` strips them before compiling;
  they change no rendered text.

## Not done

* **V31 on the 0.1.74 tree.** It loads (`--pack <v31 pack> --native <v31 gguf> --ple-gguf <v31 gguf> --spec 4
  --prefill 4096`) but the routing is wrong — 8 CPU experts per layer, first token EOS — because the pack layout
  changed between 0.1.49.1 and 0.1.74. Unifying both models on one binary set needs a 65 GB pack rebuild with the
  0.1.74 packer, then the same verification this file records for Qwen4.
* **The abliterated Qwen4.** The GGUF path is the official Unsloth UD-Q4_K_M (not abliterated). Abliterated Qwen4
  exists only as the `.strata` tiers (Compact 10.70 / Balanced 21.08 / Ultra 26.15 GB), which the standalone
  `strata-q4-lite.exe` reads at 10–26 tok/s — the slow engine above.
