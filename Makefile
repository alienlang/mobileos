# Set ALIEN_HOME to an Alien checkout built at the commit in ALIEN_REV.
ALIEN_HOME ?= ../alien
RUN = $(ALIEN_HOME)/build/alien-run --lib-dir $(ALIEN_HOME)/lib
export GIT_NO_REPLACE_OBJECTS := 1

# Check commits that are not on origin/main yet. With none, or before the first push, check the whole history.
# Override BASE to verify an explicit push range; HEAD must match the checked-out commit.
BASE ?= $(shell if git rev-parse -q --verify origin/main >/dev/null && \
	test -n "$$(git rev-list origin/main..HEAD)"; then echo origin/main; else echo root; fi)
HEAD ?= HEAD

.PHONY: check check-clean check-toolchain check-sources test-gate install-hooks

check: check-clean check-toolchain check-sources
	$(RUN) tools/check_pre_push.aln --self-test
	$(RUN) tools/check_pre_push.aln $(ALIEN_HOME) $(BASE) $(HEAD)

# Format and compile-check every committed .aln and .als file in HEAD from a fresh temporary index checkout
# (POSIX /bin/sh and dash safe; immune to assume-unchanged edits, export-ignore and stale working-tree files).
check-sources:
	@set -e; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd)"; \
	snap=$$(mktemp -d); idx=$$(mktemp); obj=$$(mktemp); \
	trap 'rm -rf "$$snap" "$$idx" "$$obj"' EXIT; \
	rm -f "$$idx"; \
	GIT_INDEX_FILE="$$idx" git -c core.attributesFile=/dev/null read-tree "$(HEAD)"; \
	GIT_INDEX_FILE="$$idx" git -c core.attributesFile=/dev/null checkout-index -a -f --prefix="$$snap/"; \
	(cd "$$snap" && \
		find . -type f \( -name '*.aln' -o -name '*.als' \) -print0 | xargs -0 -r "$$ah/build/alien-fmt" --check && \
		find . -type f -name '*.aln' -print0 | xargs -0 -r -n1 "$$ah/build/alien" --lib-dir "$$ah/lib" --lib-dir . --check-only --file && \
		find . -type f -name '*.als' -print0 | xargs -0 -r sh -c 'set -e; ah="$$1"; obj="$$2"; shift 2; for f in "$$@"; do \
			"$$ah/build/alien" --target aarch64-none --alien-s --file "$$f" --out-obj "$$obj"; done' _ "$$ah" "$$obj")

# Run integration regressions for the hygiene gate in an isolated temporary clone.
test-gate: check-toolchain
	$(RUN) tools/test_check_pre_push.aln $(ALIEN_HOME)

# Install a local Git pre-push hook that checks every actual pushed ref, tag and commit range.
# Refuses symlinks and refuses to overwrite an existing unmanaged hook.
install-hooks: check-toolchain
	@set -e; h="$$(git rev-parse --git-path hooks/pre-push)"; ah="$$(cd "$(ALIEN_HOME)" && pwd)"; \
	if [ -L "$$h" ]; then \
		echo "[FAIL] refusing to write through symlink hook: $$h"; exit 1; \
	fi; \
	if [ -e "$$h" ] && ! grep -q '^# mobileos-managed-pre-push$$' "$$h"; then \
		echo "[FAIL] refusing to overwrite unmanaged hook: $$h"; exit 1; \
	fi; \
	mkdir -p "$$(dirname "$$h")"; \
	printf '#!/bin/sh\n# mobileos-managed-pre-push\nset -e\nt=$$(mktemp)\ntrap "rm -f \"$$t\"" EXIT\ncat > "$$t"\n' > "$$h"; \
	printf 'ALIEN_HOME="$${ALIEN_HOME:-%s}"\n' "$$ah" >> "$$h"; \
	printf 'make -s check-clean check-toolchain check-sources ALIEN_HOME="$$ALIEN_HOME"\n' >> "$$h"; \
	printf '"$$ALIEN_HOME/build/alien-run" --lib-dir "$$ALIEN_HOME/lib" tools/check_pre_push.aln --pre-push "$$ALIEN_HOME" "$$t"\n' >> "$$h"; \
	chmod +x "$$h"; echo "[OK] installed $$h"

# The gate runs from the working tree, so that tree must be readable, clean and match HEAD.
check-clean:
	@set -e; st=$$(git status --porcelain --untracked-files=all); \
	test -z "$$st" || { echo "[FAIL] commit or remove local changes first"; exit 1; }
	@set -e; h1=$$(git rev-parse --verify "$(HEAD)^{commit}"); h2=$$(git rev-parse --verify HEAD); \
	test "$$h1" = "$$h2" || { echo "[FAIL] HEAD=$(HEAD) does not match the checked-out commit; check it out first"; exit 1; }

# Refuse a toolchain that is not the pinned one or has local changes.
# Clears GIT_DIR and GIT_WORK_TREE so linked worktrees and hooks still inspect ALIEN_HOME itself.
check-toolchain:
	@test -x $(ALIEN_HOME)/build/alien-run || { echo "[FAIL] no built Alien toolchain at $(ALIEN_HOME)"; exit 1; }
	@test -x $(ALIEN_HOME)/build/alien || { echo "[FAIL] no built alien CLI at $(ALIEN_HOME)"; exit 1; }
	@set -e; rev=$$(env -u GIT_DIR -u GIT_WORK_TREE git -C $(ALIEN_HOME) rev-parse --verify HEAD); \
	want=$$(cat ALIEN_REV); \
	test "$$rev" = "$$want" || { echo "[FAIL] $(ALIEN_HOME) is not at ALIEN_REV"; exit 1; }
	@set -e; st=$$(env -u GIT_DIR -u GIT_WORK_TREE git -C $(ALIEN_HOME) status --porcelain --untracked-files=all); \
	test -z "$$st" || { echo "[FAIL] $(ALIEN_HOME) has local changes"; exit 1; }
