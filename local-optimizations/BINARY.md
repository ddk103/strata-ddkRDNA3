# Deployed binary

The production engine on this machine is built from the commit this file lives in (`fe744b35` at the time of
writing; `git describe --tags --always --dirty` names it `local-gfx1100-optimized-20261205`).

| field | value |
|---|---|
| source commit | `fe744b35` (tag `local-gfx1100-optimized-20261205`) |
| build directory | `E:\Strata\build-tab2` |
| recipe | `build-rdna3-optimized.cmd` (this directory) |
| binary | `E:\Strata\fork-1010-fuse\strata.exe` |
| version string | `strata 0.1.49.1` |
| size | 43,381,760 bytes (41.4 MiB) |
| built | 2026-12-05 19:08:11 (+08:00) |
| **SHA-256** | `45927D71CD07977461BFFCD25FC8283BD7F69EDD4C3A1168B885CA8645CE95FF` |

The hash covers a rebuild from the same commit with the same recipe. It is not reproducible byte for byte across
build directories: the object files embed the build directory and a build timestamp.

## Rollback images kept next to it

| file | what it is |
|---|---|
| `strata-before-orca.exe` | upstream 0.1.49.1 as shipped (2026-11-14) — the pre-optimization reference |
| `strata-0.1.49.1-orca-sel11-old.exe` | the 2026-12-05 11:19 build (ORCA + select arm, before the commit was rebuilt) |

`strata-0.1.49.1-gfx1100-fe744b35.exe` is a copy of the deployed binary, named after this commit.

## Configuration the binary was verified with

`fork-8090-optimized-20261205.json` (this directory), with:

* `--kv int8`, `--kv-resident 20480`, `--vram-reserve-mib 2048`, `--max-context 524288`
* `env.STRATA_SELECT_FORCE11 = "1"`, `env.STRATA_PF_FUSED = "1"`
* `env.STRATA_PROMPT_COMPRESS = "0.9"`, `env.STRATA_PROMPT_COMPRESS_MIN = "50000"`

Verified after deploying this binary: `GET /health` → `loaded=true`, `images=true`, ctx 524288; decode
87.5 / 92.8 / 96.3 tok/s on a short prompt; the 300K-token prefill measured 2,583 tok/s with prompt compression
off; `strata select: prompt scorer arm = wmma (gfx1100, opt-in)` and
`prompt experts on the fused int8 kernels (STRATA_PF_FUSED=1, #136)` both present in the engine log.
