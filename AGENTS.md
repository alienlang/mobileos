# Agent Instructions

Follow the canonical Alien engineering, review, hygiene and landing rules in
[`alienlang/alien/AGENTS.md`](https://github.com/alienlang/alien/blob/main/AGENTS.md),
[`alienlang/alien/docs/agent-roles/`](https://github.com/alienlang/alien/tree/main/docs/agent-roles), and the sibling
repository template standard in
[`alienlang/alien/tools/repo-template`](https://github.com/alienlang/alien/tree/main/tools/repo-template) (with a
planned `alienlang/alien-repo-template` mirror).
This file adds only `alienlang/mobileos`-specific boundaries and gates. Read
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before changing code.

## Upstream-first and zero-duplication rules

- **Reference, never copy upstream `alienlang/alien` dependencies:** Never copy, fork, vendor, or reimplement modules
  that already exist in [`alienlang/alien`](https://github.com/alienlang/alien) (`lib/browser/*`, `lib/os/*`,
  `lib/media_*.aln`, `lib/db_mobile/*`, `lib/ml_mobile/*`, `lib/touch/*`, and stdlib modules such as `browser.*`, `os.*`,
  `html5`, `doc.markdown`, `crypto*`). Always import them directly via `--lib-dir "$ALIEN_HOME/lib"` and consume upstream
  improvements by moving `ALIEN_REV` forward once merged upstream, so every upstream improvement arrives with each
  reviewed `ALIEN_REV` bump.
- **Upstream general, UI-free OS capabilities to `alienlang/alien`:** Any general OS capability that is not
  mobile-specific (such as accessibility engines, notification/DND schedulers, calendar/DST/recurrence math,
  power/thermal governors, network policy/firewall daemons, VFS, keychain/vault, package sandbox, window management,
  IME cores, encrypted messaging stores, or terminal state machines) MUST be placed in `alienlang/alien` under
  `lib/os/` (using nested subdirectories as needed to comply with the `<= 50` files-per-dir rule) as a UI-free
  headless library so AlienOS Desktop and other form factors can reuse it without duplicating code. Pre-existing
  general modules currently in `core/` (including `a11y`, `calendar_math`, `ime`, `keychain`,
  `net_policy`, `notifications`, `pkg_sandbox`, `power_thermal`, `vfs`, and `window_mgr`) are tracked for upstream
  migration into `alienlang/alien` `lib/os/` and are not precedent for adding new general OS libraries here.
- **Keep `alienlang/mobileos` strictly mobile-specific:** Keep only mobile UI/UX views (`apps/*.aln`), mobile
  shell/form-factor composition and touch gestures, and mobile HAL/hardware bindings (`core/amhal.aln`, `hal/`) in this
  repository, composing directly over upstream `alienlang/alien/lib/` modules.
- Upstream all general-purpose compiler, stdlib, runtime, OS kernel, UI, browser, database, audio, verification and
  tooling improvements back to [`https://github.com/alienlang/alien`](https://github.com/alienlang/alien) first.
- Cryptography changes belong upstream with its maintainers.

## MobileOS boundaries

- Write regular `.aln` for `core/`, `apps/`, `tools/` and `tests/`. Keep `core/` and app logic pure (`--caps none`).
- Restrict Typed Alien-S (`.als`) to `hal/` for kernel, device, zero-GC and C-ABI boundaries.
- Non-Alien glue is restricted to `hal/web/` (`.mjs`, `.css`, `.html`) and `hal/bare/` (`.S`, `.ld`), within the
  600-line, 48 KiB and 240-byte-per-line limits enforced by `tools/scripts/check_pre_push.aln`.
- Put a one or two line `;;` comment above each definition saying what it does and why.

## Local gates

- Install the immutable trusted Git `pre-commit` and `pre-push` hooks once per clone or worktree with
  `make install-hooks ALIEN_HOME=/path/to/alien`. Never bypass the gate.
- Run `make check ALIEN_HOME=/path/to/alien` before every push.
- Run `make test ALIEN_HOME=/path/to/alien` (or `make test-gate ALIEN_HOME=/path/to/alien`) whenever changing
  `Makefile`, `.githooks/`, CI workflows, or `tools/scripts/check_pre_push.aln`.
- Merges into `main` via pull request rely on the active GitHub repository ruleset (`main`, enforcing linear history,
  no branch deletion, and no force pushes) alongside the base-pinned `.github/workflows/pre-push-gate.yml` check
  (`Pure-Alien Pre-Push Gate (Trusted Base)`) and `.github/workflows/ci.yml` (`Hygiene Gate, Source Checks, and Tests`).
- Landing external contributor PRs onto `main`: because the active `main` ruleset enforces linear history, maintainers
  land reviewed PRs as a canonical reviewed squash commit (preserving the external contributor as `Author`, with
  canonical maintainer `Committer`, `Co-authored-by:` bot trailer, and `Reviewed-By:` including 3-LLM panel on critical
  paths, while all commits must pass non-corporate email, `Signed-off-by:`, IP, ASCII, format, size, and boundary
  checks; `--no-ff` merges are only possible for configured ruleset bypass actors). Direct non-maintainer commits on
  first-parent `main` are rejected.
- Bumping `ALIEN_REV`: every `ALIEN_REV` bump on `main` requires a 3-LLM `Reviewed-By:` trailer. When an `ALIEN_REV`
  toolchain bump introduces new stdlib or compiler APIs, land it locally in two steps:
  1. Land the `ALIEN_REV` bump commit first (keeping all sources compiling cleanly under both the old and new
     toolchains) through the normal installed hooks (`pre-commit` + `pre-push` + 3-LLM `Reviewed-By:`).
  2. Rebuild Alien at the new revision, refresh your local hook snapshot against the updated `origin/main` with
     `make install-hooks INSTALL_HOOKS_REF=origin/main ALIEN_HOME=/path/to/alien`, and then commit and push the
     follow-up source changes using the new APIs.
  During CI push runs where `ALIEN_REV` changes relative to the trusted base commit, `.github/workflows/ci.yml` also
  runs the base-pinned gate with `--skip-compile` (enforcing all IP, OSS, ASCII, identity, trailer, format, and size
  rules) and immediately compile-checks and tests all candidate sources against the new `ALIEN_REV` toolchain via
  `make check-sources` and `make test-suite`; the gate regressions run as parallel `make test-gate GATE_SHARD=K/N` jobs.
- Mark plans as plans and never report a skipped gate as passed.
