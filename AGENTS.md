# Agent Instructions

Follow the canonical Alien engineering, review, hygiene and landing rules in
[`alienlang/alien/AGENTS.md`](https://github.com/alienlang/alien/blob/main/AGENTS.md) and
[`alienlang/alien/docs/agent-roles/`](https://github.com/alienlang/alien/tree/main/docs/agent-roles).
This file adds only `alienlang/mobileos`-specific boundaries and gates. Read
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before changing code.

## Upstream-first rule

- Upstream all general-purpose compiler, stdlib, runtime, OS kernel, UI, browser, database, audio, verification and
  tooling improvements back to [`https://github.com/alienlang/alien`](https://github.com/alienlang/alien) first.
- Never copy or fork upstream modules here. Consume them by moving `ALIEN_REV` forward once merged upstream.
- Cryptography changes belong upstream with its maintainers.

## MobileOS boundaries

- Write regular `.aln` for `core/`, `apps/`, `tools/` and `tests/`. Keep `core/` and app logic pure (`--caps none`).
- Restrict Typed Alien-S (`.als`) to `hal/` for kernel, device, zero-GC and C-ABI boundaries.
- Non-Alien glue is restricted to `hal/web/` (`.mjs`, `.css`, `.html`) and `hal/bare/` (`.S`, `.ld`), within the
  600-line, 48 KiB and 240-byte-per-line limits enforced by `tools/check_pre_push.aln`.
- Put a one or two line `;;` comment above each definition saying what it does and why.

## Local gates

- Run `make check ALIEN_HOME=/path/to/alien` before every push, and install the push hook with
  `make install-hooks ALIEN_HOME=/path/to/alien`. Never bypass the gate.
- Run `make test-gate ALIEN_HOME=/path/to/alien` whenever changing `Makefile` or `tools/check_pre_push.aln`.
- Mark plans as plans and never report a skipped gate as passed.
