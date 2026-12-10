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
