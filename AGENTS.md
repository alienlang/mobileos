# Agent Instructions

Follow the canonical Alien engineering, review, hygiene and landing rules in
[`alienlang/alien/AGENTS.md`](https://github.com/alienlang/alien/blob/main/AGENTS.md),
[`alienlang/alien/docs/agent-roles/`](https://github.com/alienlang/alien/tree/main/docs/agent-roles), and the sibling
repository template standard in
[`alienlang/alien/tools/repo-template`](https://github.com/alienlang/alien/tree/main/tools/repo-template) (with a
planned `alienlang/alien-repo-template` mirror).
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
  600-line, 48 KiB and 240-byte-per-line limits enforced by `tools/scripts/check_pre_push.aln`.
- Put a one or two line `;;` comment above each definition saying what it does and why.

## Local gates

- Install the immutable trusted Git `pre-commit` and `pre-push` hooks once per clone or worktree with
  `make install-hooks ALIEN_HOME=/path/to/alien`. Never bypass the gate.
- Run `make check ALIEN_HOME=/path/to/alien` before every push.
- Run `make test ALIEN_HOME=/path/to/alien` (or `make test-gate ALIEN_HOME=/path/to/alien`) whenever changing
  `Makefile`, `.githooks/`, CI workflows, or `tools/scripts/check_pre_push.aln`.
- Merges into `main` via pull request rely on GitHub branch protection and required reviews alongside the base-pinned
  `.github/workflows/pre-push-gate.yml` check.
- Landing external contributor PRs onto `main`: maintainers land reviewed PRs either as a canonical reviewed squash
  commit (preserving the external contributor as `Author`, with canonical maintainer `Committer`, `Co-authored-by:` bot
  trailer, and `Reviewed-By:`) or as a canonical reviewed `--no-ff` merge commit on `main` (first-parent on `main`
  carries canonical maintainer `Committer`, `Co-authored-by:` bot trailer, and `Reviewed-By:` including 3-LLM panel on
  critical paths, while non-first-parent PR commits preserve contributor identity and must still pass all non-corporate
  email, `Signed-off-by:`, IP, ASCII, format, size, and boundary checks). Direct non-maintainer commits on first-parent
  `main` are rejected.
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
  `make check-sources` and `make test`.
- Mark plans as plans and never report a skipped gate as passed.
