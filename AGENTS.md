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

## Review, and what public history records

Review happens before a change lands, and its record stays outside this repository. Public history doesn't
name reviewers, authors' affiliations, or models and providers at all.

- **Forbidden attribution trailers:** the gate refuses `Reviewed-By:`, `Author-Families:` and
  `Provider-Block-Fallback:` anywhere in the raw message of every introduced commit, in the trailer block or
  the body, on any path and in every mode. Letter case, spaces, tabs, indentation and a bare carriage return
  don't disguise a key, because the gate splits every kind of line ending and squeezes each key before its
  first colon. Older callers may still pass `--skip-review-trailer`, and the gate accepts the flag so they
  keep running, but it excuses nothing; no hook, workflow or `Makefile` rule here passes it any more.
- **What the gate covers:** the commit-message checks apply to the commits a range introduces
  (`--base..--head`, with `root` meaning the whole history reachable from `--head`). When `--head` names an
  annotated tag, the gate checks that tag's headers and the private text and ASCII of the whole tag object,
  but the tag message sits outside the commit range and doesn't get the commit-message checks, and the gate
  doesn't enumerate other tags. Don't put attribution in a tag message either; that's a rule for the person
  tagging, not something the gate can see.
- **Model and provider names:** don't put them in commit messages, gates, docs or workflows. The gate carries
  no list of such names, since writing one into it would break the rule it would enforce, so it can't
  recognise a name on its own. What it does scan for is private text (internal hostnames, UUIDs, private
  addresses, workstation paths, credential prefixes and hashed proprietary identifiers) plus blocked tokens
  the environment supplies, in commit objects, added diff lines and scanned blobs. Model-name scrubbing
  belongs to the external publication guards, while this gate enforces the three forbidden trailers itself,
  on pre-push and in CI alike.
- **How much review a change needs:** critical paths need three independent reviews, even when only one path
  in the commit is critical, and every other commit on `main` needs at least one. The lists below live in
  `tools/scripts/check_pre_push.aln`, and the gate's self-test checks the classifier, but the range gate
  doesn't consult it: every commit answers to the same message rule, so the classification tells maintainers
  how much review to get before landing rather than deciding whether a message passes.
  - `Makefile`, `ALIEN_REV`, everything under `.github/`, `.githooks/`, `tools/` and `hal/`, and files in `core/` named
    for consent, PIN, sandbox, security or capability.
  - **Crypto paths:** the files in `CRYPTO-FILES`, and every path with a name from `CRYPTO-NAMES` or `CRYPTO-WORDS` in
    any letter case. Names count for every `.aln` and `.als` file outside `tests/` and `docs/`, and for every file
    under `core/`, `hal/`, `tools/`, `lib/`, `src/` and `ext/`. A new file with such a name is critical from the start.
  - **Access files:** the files in `ACCESS-FILES`.
- **What belongs in `CRYPTO-FILES`:** a file whose name does not say so, but which makes, chooses, checks or compares a
  hash, MAC, signature, key, PIN, salt or random number, or vouches for one, when a trust decision depends on the
  result. Trust decisions are who gets access, what counts as consent, which data is genuine, and what the user is told
  is genuine.
  - A fingerprint of the user's or an app's content that is shown to the user counts, because the user may rely on it.
    A hash of program state, even if shown, or of drawn pixels, does not count. Neither does a counter that nobody has
    to keep secret.
  - There's no hash inventory any more, and `tools/test_review_rule.aln` keeps no matching list, so
    `make test-gate` won't catch a file that starts using a hash without being listed. That check belonged to
    the old trailer rule and went with it. When a file in `core/`, `apps/` or `hal/` starts using a hash, work
    out whether anyone relies on the result and list the file in the same change if they do.
- **What belongs in `ACCESS-FILES`:** any other file in `core/` or `apps/` where a mistake could let an app reach a
  file, host, sensor or other app without a grant, change what a consent prompt says or who answers it, or show or
  accept something it should not while the phone is locked. `core/raster.aln` is listed because it draws the prompt and
  dims what is behind it. A file that only draws its own screen, calculates or stores, and leaves every such decision
  to another file, does not belong. `core/app_broker.aln` is in both lists: it decides access, and it checks the signer
  keys of packages against the keyring.
- **Keep the lists current:** when you add, rename or split such a file, or an unlisted file starts to do this, add its
  path to the list in `tools/scripts/check_pre_push.aln` in the same change. The self-test reads both lists
  directly, so there's no second copy to keep in step. If unsure, list it.
- **Merges:** every introduced commit answers for its own message, identity, tree and diffs, first-parent or
  not, so a merge can't carry a side commit's attribution trailer into the public history. Identity rules
  still differ by position, since first-parent commits on `main` need the canonical committer while merged
  side commits need a clean contributor identity.
- **When a change to these rules takes effect:** pushes and pull requests are judged by the gate already on `main`, or
  by the base commit's gate in CI, so a newly forbidden key or a newly listed file counts only after the commit that
  adds it has landed. A change to the gate therefore has to pass the older gate too, in one commit that leaves
  both readings green.
- **Older commits:** on an up-to-date `main`, `make check` judges the whole history again and no commit is exempt.
  Before a change to the message rule lands, check the whole history with
  `make check-quick BASE=root ALIEN_HOME=/path/to/alien`, because a range check over new commits won't see an
  older message the new rule would refuse.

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
  `Makefile`, `.githooks/`, CI workflows, or `tools/scripts/check_pre_push.aln`. A change to the attribution rule also
  needs a row in `tools/test_review_rule.aln`.
- Every `tests/test_*.aln` needs its own line in `test-root-suites`, in the same plain form as the others. The one
  exception is `tests/test_anti_vendor.aln`, which only `test-gate` runs. Suites in `tests/*/` are found on their own,
  deeper ones never run. `make test-gate` fails when a suite is left out.
- Record no review in the commit at all. A landing commit carries the bot `Co-authored-by:` line and, when
  a contributor signed the change off, a clean `Signed-off-by:` line; it carries no other co-author, though
  a pull request or merged side commit may. Keep those trailers together in Git's final trailer block, which
  is what `git interpret-trailers --parse --no-divider` reads:
  the last paragraph, not counting blank lines or `#` comments after it. The forbidden attribution keys are
  refused wherever they stand, trailer block or body, and the gate reads the raw message while ignoring every
  Git setting that could change how a trailer is read.
- Merges into `main` via pull request rely on the active GitHub repository ruleset (`main`, enforcing linear history,
  no branch deletion, and no force pushes) alongside the base-pinned `.github/workflows/pre-push-gate.yml` check
  (`Pure-Alien Pre-Push Gate (Trusted Base)`) and `.github/workflows/ci.yml` (`Hygiene Gate, Source Checks, and Tests`).
- Landing external contributor PRs onto `main`: because the active `main` ruleset enforces linear history, maintainers
  land reviewed PRs as a canonical squash commit, preserving the external contributor as `Author`, with the
  canonical maintainer as `Committer` and the `Co-authored-by:` bot trailer. Review the change as deeply as
  its paths need before you land it, and record none of that review in the commit. All commits must still pass
  the non-corporate email, `Signed-off-by:`, IP, ASCII, format, size and boundary checks, and `--no-ff` merges
  are only possible for configured ruleset bypass actors. A merge wouldn't hide anything in any case, since
  the gate judges every introduced commit on its own message, crypto paths included. Direct non-maintainer
  commits on first-parent `main` are rejected.
- Bumping `ALIEN_REV`: `ALIEN_REV` is a critical path, so get three independent reviews of a bump before it
  lands on `main`, without recording them in the commit. When an `ALIEN_REV` toolchain bump introduces new
  stdlib or compiler APIs, land it locally in two steps:
  1. Land the `ALIEN_REV` bump commit first (keeping all sources compiling cleanly under both the old and new
     toolchains) through the normal installed hooks (`pre-commit` + `pre-push`).
  2. Rebuild Alien at the new revision, refresh your local hook snapshot against the updated `origin/main` with
     `make install-hooks INSTALL_HOOKS_REF=origin/main ALIEN_HOME=/path/to/alien`, and then commit and push the
     follow-up source changes using the new APIs.
  During CI push runs where `ALIEN_REV` changes relative to the trusted base commit, `.github/workflows/ci.yml` also
  runs the base-pinned gate with `--skip-compile` (enforcing all IP, OSS, ASCII, identity, attribution, format, and size
  rules) while parallel jobs compile-check and test all candidate sources against the new `ALIEN_REV` toolchain via
  `make check-sources` and `make test-suite PRODUCT_SHARD=K/N`; the gate regressions run as parallel
  `make test-gate GATE_SHARD=K/N` jobs. A new `tests/*/` directory needs a product shard assignment in `Makefile` in
  the same change, because an unassigned directory fails both product shards.
- The gate understands `--shard K/N`, and CI doesn't use it yet. The gate slices the introduced range into N
  contiguous pieces from its own enumeration and judges only piece K. The whole-range net diff and the `--pr`
  merged-tree checks belong to shard 1 alone, merged tree included when a PR introduces no commits but its
  endpoints differ, so every commit still gets judged exactly once between the shards. Shard 1 isn't an average
  shard, because earlier slices take the remainder and its whole-range work rides on top of that, so expect it to
  run longest and size a matrix for it. `GATE_RANGE_SHARD=K/8 make check-pre-push-shard` runs one piece locally,
  and the supported selector is an environment value or no value at all, with unset meaning `1/1`. Make expands
  `:=`, `::=`, `:::=` and `!=` before it reads the Makefile, and the last two then look just like a typed recursive
  value, so the target captures the value's origin where this Makefile sets the capture up rather than trusting its
  spelling. It refuses every other effective origin that capture can see, which includes the command line,
  `MAKEFLAGS` and `GNUMAKEFLAGS`, along with a selector assignment, target-specific ones included, supplied through
  `--eval`, `MAKEFILES` or another makefile read before this one. An assignment make doesn't apply can't select
  anything, so a `?=` beside an environment value or a plain `--eval` under `-e` leaves the environment value in
  charge. The order is the whole point of that makefile case, though, because a makefile read before this one says
  nothing about one read after it: makefile code that runs after the capture can replace it. Late `$(eval ...)`, later
  makefiles, and target-specific overrides of the internal `GATE_RANGE_SHARD_ORIGIN` and `GATE_RANGE_SHARD_VALUE`
  capture variables are unsupported hostile invocations, alongside caller-supplied recipes, `SHELL` and dry-run
  options, and the target doesn't promise to refuse any of them. CI
  calls the gate itself rather than this target, and the workflow can only start passing the flag in a follow-up,
  because a push run copies the gate from `PUSH_BEFORE` and the older gate refuses an unknown `--shard`:
  capability first, caller second, as with `ALIEN_REV` above. That follow-up's matrix must pass every job the same
  pinned base and head SHAs, plus its own shard, on the gate command line, and it mustn't let a runner resolve a
  moving ref for itself or fall back to a default shard. Exact-once also assumes every runner computes the same
  `git rev-list` order for that pinned range on the same runner image, since different endpoints or a different
  order could judge a commit twice or leave it out altogether.
- Mark plans as plans and never report a skipped gate as passed.
