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
  general modules currently in `core/` (including `a11y`, `calendar_math`, `ime`,
  `net_policy`, `notifications`, `pkg_sandbox`, `power_thermal`, `vfs`, and `window_mgr`) are tracked for upstream
  migration into `alienlang/alien` `lib/os/` and are not precedent for adding new general OS libraries here.
- **Keep `alienlang/mobileos` strictly mobile-specific:** Keep only mobile UI/UX views (`apps/*.aln`), mobile
  shell/form-factor composition and touch gestures, and mobile HAL/hardware bindings (`core/amhal.aln`, `hal/`) in this
  repository, composing directly over upstream `alienlang/alien/lib/` modules.
- Upstream all general-purpose compiler, stdlib, runtime, OS kernel, UI, browser, database, audio, verification and
  tooling improvements back to [`https://github.com/alienlang/alien`](https://github.com/alienlang/alien) first.
- Cryptography changes belong upstream with its maintainers.

## Who must review what

Critical paths need reviews from three distinct model families, everything else from one. The aim is independent
opinions from different families, not particular providers. The lists named here, and the accepted reviewer names
(`reviewer-bits`), are in `tools/scripts/check_pre_push.aln`.

- **Families:** Gemini, Claude, OpenAI and `muse` are the four designated families. Any three of them make a full
  review, and a fourth is welcome. Only literal lowercase `muse` names its family. Some reviewer names count as a
  review but fill none of the three seats.
- **Who may take a seat:** if a reviewer model refuses, errors or is not available, another family or another version
  that fills a seat may take its seat. Being an accepted reviewer name is not enough, because a secondary version
  counts as a review without filling one. The trailer names the model that really ran. The author's own family may
  fill one of the three seats, but it is not an independent opinion, so at least two seats go to other families. The
  gate counts families and cannot see who wrote a change.
- **Critical paths** need three distinct families, even when only one path in the commit is critical. They are:
  - `Makefile`, `ALIEN_REV`, everything under `.github/`, `.githooks/`, `tools/` and `hal/`, and files in `core/` named
    for consent, PIN, sandbox, security or capability.
  - **Crypto paths:** the files in `CRYPTO-FILES`, and every path with a name from `CRYPTO-NAMES` or `CRYPTO-WORDS` in
    any letter case. Names count for every `.aln` and `.als` file outside `tests/` and `docs/`, and for every file
    under `core/`, `hal/`, `tools/`, `lib/`, `src/` and `ext/`. A new file with such a name is critical from the start.
  - **Access files:** the files in `ACCESS-FILES`.
- **Every other commit on `main`** needs a passing review from at least one family.
- **What belongs in `CRYPTO-FILES`:** a file whose name does not say so, but which makes, chooses, checks or compares a
  hash, MAC, signature, key, PIN, salt or random number, or vouches for one, when a trust decision depends on the
  result. Trust decisions are who gets access, what counts as consent, which data is genuine, and what the user is told
  is genuine.
  - A fingerprint of the user's or an app's content that is shown to the user counts, because the user may rely on it.
    A hash of program state, even if shown, or of drawn pixels, does not count. Neither does a counter that nobody has
    to keep secret.
  - Every file in `core/`, `apps/` and `hal/` that uses a hash must be a critical path or have one line of reason in
    `tools/test_review_rule.aln`; `make test-gate` fails otherwise. Before you add a reason, check that nobody relies
    on the hash.
- **What belongs in `ACCESS-FILES`:** any other file in `core/` or `apps/` where a mistake could let an app reach a
  file, host, sensor or other app without a grant, change what a consent prompt says or who answers it, or show or
  accept something it should not while the phone is locked. `core/raster.aln` is listed because it draws the prompt and
  dims what is behind it. A file that only draws its own screen, calculates or stores, and leaves every such decision
  to another file, does not belong.
- **Keep the lists current:** when you add, rename or split such a file, or an unlisted file starts to do this, add its
  path to the list and to the matching list in `tools/test_review_rule.aln` in the same change. If unsure, list it.
- **Merges:** a merge commit is judged by every path it changes against each parent. The commits it brings in are not
  judged one by one, except those that touch a crypto path, which each need their own three families.
- **When a change to these rules takes effect:** pushes and pull requests are judged by the gate already on `main`, so
  a new reviewer name or listed file counts only after the commit that adds it has landed.
- **Older commits:** on an up-to-date `main`, `make check` judges the whole history again by the lists as they read
  today, and no commit is exempt. On a topic branch it skips reviews by default, so before a change to the lists lands,
  check the whole history with reviews: `make check-quick BASE=root PRE_PUSH_REVIEW_FLAG= ALIEN_HOME=/path/to/alien`.
  If `main` changed a file with too few families before it was listed, move its sensitive code to a new file that is
  listed from the start.

## MobileOS boundaries

- Write regular `.aln` for `core/`, `apps/`, `tools/` and `tests/`. Keep `core/` and app logic pure (`--caps none`).
- Restrict Typed Alien-S (`.als`) to `hal/` for kernel, device, zero-GC and C-ABI boundaries.
- Non-Alien glue is restricted to `hal/web/` (`.mjs`, `.css`, `.html`) and `hal/bare/` (`.S`, `.ld`), within the
  600-line, 48 KiB and 240-byte-per-line limits enforced by `tools/scripts/check_pre_push.aln`.
- Documentation media assets are restricted to direct files under `docs/assets/` (no subdirectories or non-media files,
  mode `100644`, clean ASCII filenames, `.gif`, `.png`, and static allowlisted `.svg`, capped at 5 MiB per file and
  20 MiB total across the tree), structurally validated and private-text scanned by `tools/scripts/check_pre_push.aln`.
- Put a one or two line `;;` comment above each definition saying what it does and why.

## Local gates

- Install the immutable trusted Git `pre-commit` and `pre-push` hooks once per clone or worktree with
  `make install-hooks ALIEN_HOME=/path/to/alien`. Never bypass the gate.
- The hooks take the gate from your local `origin/main`, so a push to `main` is refused unless that is the commit the
  remote has as `main`. A remote without a `main` branch is accepted. If your `origin/main` is out of date, run
  `git fetch origin main`, rebase onto `origin/main`, reinstall the hooks with
  `make install-hooks INSTALL_HOOKS_REF=origin/main ALIEN_HOME=/path/to/alien`, and push again. Rebase first, because an
  older `Makefile` may not install newer hooks. Also reinstall hooks from before this check was added.
  - If the refused remote is another one, such as a fork, its `main` must equal `origin/main` first. Bring it up to date on
    the server, or push a topic branch instead.
- Run `make check ALIEN_HOME=/path/to/alien` before every push.
- Run `make test ALIEN_HOME=/path/to/alien` (or `make test-gate ALIEN_HOME=/path/to/alien`) whenever changing
  `Makefile`, `.githooks/`, CI workflows, or `tools/scripts/check_pre_push.aln`. A change to the review rule also needs
  a row in `tools/test_review_rule.aln`.
- Every `tests/test_*.aln` needs its own line in `test-root-suites`, in the same plain form as the others. The one
  exception is `tests/test_anti_vendor.aln`, which only `test-gate` runs. Suites in `tests/*/` are found on their own,
  deeper ones never run. `make test-gate` fails when a suite is left out.
- Write each review as one line, `Reviewed-By: <name>[, ...] (0C/0H/0M[/NL])`, with single spaces, no tabs and no
  indented next line. Keep all trailers together in Git's final trailer block, which is what
  `git interpret-trailers --parse --no-divider` reads: the last paragraph, not counting blank lines or `#` comments
  after it. A review line above that block is refused. The gate reads the raw message and ignores every Git setting
  that could change it.
- Merges into `main` via pull request rely on the active GitHub repository ruleset (`main`, enforcing linear history,
  no branch deletion, and no force pushes) alongside the base-pinned `.github/workflows/pre-push-gate.yml` check
  (`Pure-Alien Pre-Push Gate (Trusted Base)`) and `.github/workflows/ci.yml` (`Hygiene Gate, Source Checks, and Tests`).
- Landing external contributor PRs onto `main`: because the active `main` ruleset enforces linear history, maintainers
  land reviewed PRs as a canonical reviewed squash commit (preserving the external contributor as `Author`, with
  canonical maintainer `Committer`, `Co-authored-by:` bot trailer, and `Reviewed-By:` with three distinct designated
  panel families on critical paths, while all commits must pass non-corporate email, `Signed-off-by:`, IP, ASCII,
  format, size, and boundary checks; `--no-ff` merges are only possible for configured ruleset bypass actors). A merge is
  refused when it brings in a crypto commit without its own review by three families, so squash such a branch. Direct
  non-maintainer commits on first-parent `main` are rejected.
- Bumping `ALIEN_REV`: every `ALIEN_REV` bump on `main` requires a `Reviewed-By:` trailer with three distinct
  designated panel families. When an `ALIEN_REV` toolchain bump introduces new stdlib or compiler APIs,
  land it locally in two steps:
  1. Land the `ALIEN_REV` bump commit first (keeping all sources compiling cleanly under both the old and new
     toolchains) through the normal installed hooks (`pre-commit` + `pre-push` + three-family `Reviewed-By:`).
  2. Rebuild Alien at the new revision, refresh your local hook snapshot against the updated `origin/main` with
     `make install-hooks INSTALL_HOOKS_REF=origin/main ALIEN_HOME=/path/to/alien`, and then commit and push the
     follow-up source changes using the new APIs.
  During CI push runs where `ALIEN_REV` changes relative to the trusted base commit, `.github/workflows/ci.yml` also
  runs the base-pinned gate with `--skip-compile` (enforcing all IP, OSS, ASCII, identity, trailer, format, and size
  rules) and immediately compile-checks and tests all candidate sources against the new `ALIEN_REV` toolchain via
  `make check-sources` and `make test-suite`; the gate regressions run as parallel `make test-gate GATE_SHARD=K/N` jobs.
- Mark plans as plans and never report a skipped gate as passed.
