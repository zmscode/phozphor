# Rules

This repository follows guardian's rules (Power of Ten and parts of TigerStyle) for Zig. Read [docs/rules.md](docs/rules.md) first: it is `guardian agents zig`, so regenerate it rather than edit it. The rules below are this repository's own, on top.

- Zig is 0.17.1. Trust the std source over memory.
- The library, `src`, depends on the standard library alone. It knows nothing of the apps that use it.
- Nothing in `src` allocates or keeps global state.
- `src/icons` is written by `zig build generate`. Never edit it.
- The generator refuses what it doesn't fully understand, and names the file. It never skips or approximates.
- Phosphor's package, in `source`, is data. Never run anything from it.
- Australian spelling, in code too. No emoji.
- A new exception to guardian's rules needs approval before it is written, and a row in `docs/exceptions.md`.

## Checks

```bash
zig build unit       # the tests alone
zig build test       # and formatting, the generated files, what is in binaries, and the example
zig build compare    # every icon against macOS's renderer
guardian check       # before saying work is done
```

Once per clone, turn on the commit hook:

```bash
git config core.hooksPath tools/hooks
```
