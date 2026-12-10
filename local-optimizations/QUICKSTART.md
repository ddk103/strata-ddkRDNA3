# Quickstart

Nothing is missing from this repository. If a run config stops with a missing-file error, it is
because the published configs carry the absolute paths of the machine they were measured on.

## Placeholders used in the example configs

| placeholder | what to put there |
| --- | --- |
| `<ENGINE_DIR>` | the directory holding your built `strata.exe` |
| `<PACK_DIR>` | the pack directory that belongs to your GGUF |
| `<MODEL_DIR>` | the directory holding the GGUF shards |
| `<MTP_DIR>` | the MTP draft block directory |
| `<PROFILE_FILE>` | the expert profile `.bin` you trained, if you use one |
| `<LOG_DIR>` | any writable directory for the engine log |

## Step 0 - let the checker name what is missing

```powershell
.\check-config.ps1 -Config ..\gfx1100\configs\fork-8090.example.json
```

It reads the config, validates **every** path in it (engine, pack, model, MTP, profile, log,
lib dirs and the `env` tuning tables) and prints one line per path:

| state | meaning |
| --- | --- |
| `OK` | the path resolves |
| `PLACE` | still a `<PLACEHOLDER>` from the example file - replace it |
| `MISS` | does not exist on this machine - the engine would stop here |

Exit code 0 means the config can start. The engine only ever names the first file it cannot
open; this names all of them.


## Building: one dependency the source tree does not carry

`CMakeLists.txt` needs a llama.cpp / `ggml` tree. Either let it fetch one (needs GitHub access), or
point it at a checkout you already have:

```powershell
cmake -S engine -B build-hip -G Ninja -DCMAKE_BUILD_TYPE=Release `
  -DSTRATA_ENABLE_HIP=ON -DSTRATA_ENABLE_CUDA=OFF `
  -DCMAKE_HIP_ARCHITECTURES=gfx1100 `
  -DSTRATA_GGML_DIR=<path to a llama.cpp checkout that has ggml/>
```

Verified 2026-12-10: this tree configures in about 10 s with ROCm 7.x `clang++`, Ninja and MSVC
2022+ on PATH. Without `STRATA_GGML_DIR` and without GitHub access, configure stops at
`CMake step for strata_llamacpp failed` - that is the dependency, not a missing source file.

## Minimum steps

1. Build the engine (see [RUNBOOK-ENGINE.md](RUNBOOK-ENGINE.md) and `build-rdna3-optimized.cmd`).
2. Copy `gfx1100/configs/fork-8090.example.json`, then replace every `<...>` with your own path.
3. Check each path in the copy exists before starting — the engine names the first one it cannot open:

   ```
   strata serve --config my-config.json --port 8090
   ```

4. The tuning notes in [README.md](README.md) say which switches matter.

## What is deliberately not in the repository

- the model weights and packs (tens of GB; get your own GGUF and build its pack)
- the built `strata.exe` (41 MB; build it, or use `BINARY.md` as the record of what this machine runs)
- the engine logs and `build-*/` directories
