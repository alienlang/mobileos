# Set ALIEN_HOME to an Alien checkout built at the commit in ALIEN_REV.
ALIEN_HOME ?= ../alien
export GIT_NO_REPLACE_OBJECTS := 1

# Toolchain suffix groundwork, not native Windows support: these recipes are POSIX shell, so Windows still
# needs POSIX make and tools from MSYS2 or Git Bash (mktemp, find, xargs, chmod and the rest), and the pinned
# ALIEN_REV has not been proven running the hooks or the full gates as a native Windows toolchain. Within
# that scope, every entry point resolves one suffix from the four tools that are actually present. A lone
# spelling wins on either host, so a plain MSYS2 build and a copied .exe build both work, as does a partial
# layout or stand-in holding only alien-run or alien-run.exe. When both spellings are present Windows_NT
# takes .exe and other hosts take the plain name; with neither, Windows_NT names .exe so the error points
# at the build that host expects. A mixed layout therefore fails check-toolchain instead of quietly mixing
# tools. The hooks, the pre-push gate and the Wasm32 parity suite spell out the same rule, because each one
# can also run without make having resolved anything for it first.
EXE := $(shell p=; e=; for b in alien alien-run alien-fmt alien-compiler; do if test -f "$(ALIEN_HOME)/build/$$b"; then p=1; fi; if test -f "$(ALIEN_HOME)/build/$$b.exe"; then e=1; fi; done; if test -n "$$e" && { test -z "$$p" || test "$(OS)" = Windows_NT; }; then echo .exe; elif test -z "$$p" && test "$(OS)" = Windows_NT; then echo .exe; fi)

# Refuse make -i before any recipe runs: it ignores failed recipes, so a failed check would exit 0. Make keeps its
# one-letter options in the first word of MAKEFLAGS; a long option there is not -i.
ifneq (,$(findstring i,$(filter-out --%,$(firstword -$(MAKEFLAGS)))))
$(error [FAIL] make -i (--ignore-errors) would report failed checks as passed; run make without it)
endif
# On the command line, MAKEFLAGS=... replaces the options that the check above reads, and GNUMAKEFLAGS=... is applied
# only after this file is read. Refuse both. This guards against accidents: the hooks and CI are the trusted gate.
ifneq (,$(filter command,$(origin MAKEFLAGS) $(origin GNUMAKEFLAGS)))
$(error [FAIL] MAKEFLAGS=... or GNUMAKEFLAGS=... on the command line can hide make -i; pass the options themselves)
endif

# Check commits that are not on refs/remotes/origin/main yet. With none, or before the first push, check the whole history.
# Override BASE to verify an explicit push range; HEAD must match the checked-out commit.
BASE ?= $(shell if git show-ref --verify --quiet refs/remotes/origin/main && \
	test -n "$$(git rev-list refs/remotes/origin/main..HEAD)"; then echo refs/remotes/origin/main; else echo root; fi)
HEAD ?= HEAD
PRE_PUSH_BASE ?= $(BASE)
PRE_PUSH_BRANCH := $(shell git rev-parse --abbrev-ref HEAD 2>/dev/null)
PRE_PUSH_FF_FLAG ?= $(if $(filter main,$(PRE_PUSH_BRANCH)),$(if $(filter root,$(PRE_PUSH_BASE)),,--require-ff),)
INSTALL_HOOKS_REF ?= HEAD

.PHONY: check check-quick check-pre-push check-pre-push-shard check-clean check-toolchain check-sources build-web serve clean test test-suite test-root-suites test-gate test-wasm-parity install-hooks

PORT ?= 8080

# check-quick only makes a bad commit fail early. check passes only when check-sources and the full gate pass too.
check: check-clean check-toolchain check-quick check-sources check-pre-push

# On the check path nothing compiles until check-quick has passed, also under -j and -k. Run on their own, as in CI,
# check-sources and check-pre-push do not need it.
ifneq (,$(filter check,$(or $(MAKECMDGOALS),check)))
check-sources check-pre-push: check-clean check-quick
endif

# Copy the committed gate into an isolated temp directory "$$gdir", removed on exit, so sibling files under
# tools/scripts/ can never shadow stdlib modules (e.g. str.aln). The live test is needed by --self-test only, which
# fails without it; the hooks never run --self-test, so they do not copy it.
define GATE_COPY
set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	gdir="$$(mktemp -d)"; \
	cleanup() { rm -rf -- "$$gdir"; }; \
	on_sig() { cleanup; exit 130; }; \
	trap 'cleanup' EXIT; \
	trap 'on_sig' HUP INT TERM; \
	git -c core.attributesFile=/dev/null show "$(HEAD):tools/scripts/check_pre_push.aln" > "$$gdir/check_pre_push.aln"; \
	if git -c core.attributesFile=/dev/null cat-file -e "$(HEAD):tools/scripts/check_anti_vendor.aln" 2>/dev/null; then \
		git -c core.attributesFile=/dev/null show "$(HEAD):tools/scripts/check_anti_vendor.aln" > "$$gdir/check_anti_vendor.aln"; \
	fi; \
	if git -c core.attributesFile=/dev/null cat-file -e "$(HEAD):tools/scripts/check_pre_push_live_test.aln" 2>/dev/null; then \
		git -c core.attributesFile=/dev/null show "$(HEAD):tools/scripts/check_pre_push_live_test.aln" > "$$gdir/check_pre_push_live_test.aln"; \
	fi
endef

# Check the commit range with the copied gate.
define GATE_RANGE
ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" "$$gdir/check_pre_push.aln" \
		--base "$(PRE_PUSH_BASE)" --head "$(HEAD)" --trusted-ref "$(HEAD)" $(PRE_PUSH_FF_FLAG)
endef

# Run the commit range check without compiling, so a bad message, path or format fails in seconds. A pass proves
# nothing about compilation, so the gate's own [PASS] line is withheld.
check-quick: check-toolchain
	@$(GATE_COPY); \
	if out="$$($(GATE_RANGE) --skip-compile)"; then \
		echo "[QUICK] commit rules hold; this is not a pass of the compile checks or the full gate"; \
	else \
		rc="$$?"; [ -z "$$out" ] || printf '%s\n' "$$out"; exit "$$rc"; \
	fi

# Run the Pure-Alien fail-closed pre-push gate self-test, then the full commit range check.
check-pre-push: check-toolchain
	@$(GATE_COPY); \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" "$$gdir/check_pre_push.aln" --self-test; \
	$(GATE_RANGE)

# Run the range check for one shard of the committed gate. GATE_RANGE_SHARD names this run's slice of the
# range (1/1, or one of the eight shards a caller may split it into), and the gate itself partitions the
# range, so every commit is judged exactly once between the shards. The target refuses any other shard
# instead of quietly judging a slice of the range twice or not at all.
# The supported selector is an environment value or no value at all, and unset means 1/1. The target refuses
# everything else the capture below can see. Make expands some command line operators (:=, ::=, :::= and !=) before it
# reads this file, and a computed :::= or != then reports recursive flavor just like a typed 8/8, so no list of
# spellings can recover what the person supplied. The target therefore captures $(origin ...) in its own context,
# where the capture lines stand, and accepts only an environment value. That refuses an effective assignment from the
# command line, which is also how make reports assignments carried by MAKEFLAGS or GNUMAKEFLAGS, along with a selector
# assignment supplied through --eval or -E (in either flags variable too), MAKEFILES, or another makefile read before
# this one, because make has read all of those before it reaches the capture. A target-specific selector assignment
# counts too. MAKEOVERRIDES can't support the contract, because it leaves out --eval and file assignments and a caller
# can clear it. An assignment that make doesn't apply can't select anything: ?= beside an environment value, or a
# plain --eval under -e, leaves make reporting that environment value, and that value is what runs.
# The makefile read before this one doesn't stand for extra makefiles in general, and the difference matters. The
# capture is only a record of what make had read by then, so makefile code that runs after it can replace it. Late
# $(eval ...), later makefiles (a makefile read after this one, last included), and target-specific overrides of the
# internal GATE_RANGE_SHARD_ORIGIN and GATE_RANGE_SHARD_VALUE capture variables are unsupported hostile invocations.
# Caller-supplied recipes, SHELL and dry-run options belong in the same category, since they can bypass any make
# target, and this target doesn't promise to refuse any of them. The hooks and CI remain the trusted gate.
# No default assignment may stand above the capture, because ?= 1/1 would turn an unset selector into a
# file assignment and hide the distinction the recipe needs. $(value ...) hands the shell the environment
# text through an internal variable and never through the recipe text, so shell parsing can't eat literal
# quotes and make can't expand $(shell ...), $x or ${x} into the empty eighth shard, which passes without
# judging a commit. CI calls the gate directly and doesn't pass --shard yet: a push run copies the gate
# from PUSH_BEFORE, so this capability has to land before the workflow can use it.
check-pre-push-shard: override export GATE_RANGE_SHARD_ORIGIN := $(origin GATE_RANGE_SHARD)
check-pre-push-shard: override export GATE_RANGE_SHARD_VALUE := $(value GATE_RANGE_SHARD)
check-pre-push-shard: check-toolchain
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	case "$$GATE_RANGE_SHARD_ORIGIN" in \
		undefined) GATE_RANGE_SHARD=1/1 ;; \
		environment|'environment override') GATE_RANGE_SHARD="$$GATE_RANGE_SHARD_VALUE" ;; \
		*) printf '%s\n' "[FAIL] GATE_RANGE_SHARD must come from the environment, but make reports its origin as $$GATE_RANGE_SHARD_ORIGIN; set it before make, as in GATE_RANGE_SHARD=K/8 make check-pre-push-shard" >&2; exit 1 ;; \
	esac; \
	case "$$GATE_RANGE_SHARD" in 1/1|1/8|2/8|3/8|4/8|5/8|6/8|7/8|8/8) ;; *) printf '%s\n' "[FAIL] GATE_RANGE_SHARD=$$GATE_RANGE_SHARD is not 1/1, 1/8, 2/8, 3/8, 4/8, 5/8, 6/8, 7/8 or 8/8" >&2; exit 1 ;; esac; \
	$(GATE_COPY); \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" "$$gdir/check_pre_push.aln" \
		--base "$(PRE_PUSH_BASE)" --head "$(HEAD)" --trusted-ref "$(HEAD)" $(PRE_PUSH_FF_FLAG) --shard "$$GATE_RANGE_SHARD"

# Format and compile-check every committed .aln and .als file in HEAD by materializing raw blobs directly
# via `git ls-tree` + `git cat-file blob` (POSIX /bin/sh and dash safe; zero checkout-index so local
# .git/info/attributes smudge filters, assume-unchanged edits, export-ignore, and stale files cannot interfere).
check-sources:
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	snap=$$(mktemp -d); tree=$$(mktemp); obj=$$(mktemp); \
	cleanup() { rm -rf -- "$$snap" "$$tree" "$$obj"; }; \
	on_sig() { cleanup; exit 130; }; \
	trap 'cleanup' EXIT; \
	trap 'on_sig' HUP INT TERM; \
	git -c core.attributesFile=/dev/null -c core.quotePath=true ls-tree -r "$(HEAD)" > "$$tree"; \
	tab="$$(printf '\t')"; \
	while IFS="$$tab" read -r meta path; do \
		[ -n "$$meta" ] || continue; \
		case "$$path" in \
			/*|\"*|*\\*|..|../*|*/..|*/../*|.|./*|*/.|*/./*) \
				echo "[FAIL] check-sources: unsafe or quoted committed path: $$path" >&2; exit 1 ;; \
		esac; \
		case "$$path" in \
			*.aln|*.als) ;; \
			*) continue ;; \
		esac; \
		set -- $$meta; \
		if [ "$$#" -ne 3 ]; then \
			echo "[FAIL] check-sources: malformed ls-tree row" >&2; exit 1; \
		fi; \
		mode="$$1"; otype="$$2"; oid="$$3"; \
		if [ "$$otype" != "blob" ] || { [ "$$mode" != "100644" ] && [ "$$mode" != "100755" ]; }; then \
			echo "[FAIL] check-sources: non-regular Alien source entry: $$path ($$mode $$otype)" >&2; exit 1; \
		fi; \
		mkdir -p -- "$$snap/$$(dirname -- "$$path")"; \
		git -c core.attributesFile=/dev/null cat-file blob "$$oid" > "$$snap/$$path"; \
	done < "$$tree"; \
	(cd "$$snap" && \
		find . -type f \( -name '*.aln' -o -name '*.als' \) -print0 | xargs -0 -r "$$ah/build/alien-fmt$(EXE)" --check && \
		find . -type f -name '*.aln' -print0 | xargs -0 -r sh -c 'set -e; ah="$$1"; shift; for f in "$$@"; do \
			case "$$f" in \
				./hal/web/*) "$$ah/build/alien$(EXE)" --target wasm32-unknown-unknown --lib --lib-dir "$$ah/lib" --lib-dir . --check-only --file "$$f" --compiler "$$ah/build/alien-compiler$(EXE)" ;; \
				./core/*|./apps/*|./hal/linux/backup_transfer_policy.aln|./hal/linux/biometric_lockout_policy.aln|./hal/linux/bluetooth_gatt_privacy_policy.aln|./hal/linux/clock_base.aln|./hal/linux/init_linux.aln|./hal/linux/power_supply_thermal_throttle_policy.aln|./hal/linux/virtio_rng_entropy_policy.aln|./hal/linux/nfc_tap_privacy_policy.aln|./hal/linux/p5_capture_oracle.aln|./hal/linux/sensor_privacy_policy.aln|./hal/linux/factory_reset_wipe_policy.aln|./hal/linux/power_button.aln|./hal/linux/usb_c_accessory_policy.aln|./hal/linux/usb_debug_auth_policy.aln|./hal/linux/dm_verity_rootfs_policy.aln|./hal/linux/wifi_probe_privacy_policy.aln|./hal/linux/media_codec_sandbox_policy.aln|./hal/linux/recovery_auth_policy.aln) "$$ah/build/alien$(EXE)" --caps none --lib-dir "$$ah/lib" --lib-dir . --check-only --file "$$f" --compiler "$$ah/build/alien-compiler$(EXE)" ;; \
				*) "$$ah/build/alien$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --check-only --file "$$f" --compiler "$$ah/build/alien-compiler$(EXE)" ;; \
			esac; done' _ "$$ah" && \
		find . -type f -name '*.als' -print0 | xargs -0 -r sh -c 'set -e; ah="$$1"; obj="$$2"; shift 2; for f in "$$@"; do \
			"$$ah/build/alien$(EXE)" --target aarch64-none --alien-s --file "$$f" --out-obj "$$obj" --compiler "$$ah/build/alien-compiler$(EXE)"; done' _ "$$ah" "$$obj")

# Build Backend W Wasm32 browser preview into build/web/ (zero imports). The APK runner keeps its
# Dalvik callers on the heap, so it keeps --wasm-no-tail-call at -O2 with an 8192 KiB shadow stack and
# doesn't need a browser to support Wasm tail calls. Transpiled modules aren't the preview: they need
# a tail-call host, and their emitted header and the APK guide state it.
build-web: check-toolchain
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	mkdir -p build/web; \
	"$$ah/build/alien$(EXE)" --target wasm32-unknown-unknown --lib -O2 \
		--wasm-no-eh --wasm-no-tail-call --wasm-strip --wasm-min-pages 64 \
		--lib-dir "$$ah/lib" --lib-dir . \
		--file hal/web/wasm_entry.aln --out-obj build/web/mobileos.wasm --compiler "$$ah/build/alien-compiler$(EXE)"; \
	"$$ah/build/alien$(EXE)" --target wasm32-unknown-unknown --lib -O2 \
		--wasm-no-eh --wasm-no-tail-call --wasm-strip --wasm-min-pages 64 \
		--lib-dir "$$ah/lib" --lib-dir . \
		--file hal/web/wasm_ime_gestures.aln --out-obj build/web/ime_gestures.wasm --compiler "$$ah/build/alien-compiler$(EXE)"; \
	"$$ah/build/alien$(EXE)" --target wasm32-unknown-unknown --lib -O2 \
		--wasm-no-eh --wasm-no-tail-call --wasm-strip --wasm-min-pages 64 --wasm-stack-size 8192 \
		--lib-dir "$$ah/lib" --lib-dir . \
		--file hal/web/wasm_apk.aln --out-obj build/web/apk.wasm --compiler "$$ah/build/alien-compiler$(EXE)"; \
	cp hal/web/index.html hal/web/style.css hal/web/app.mjs build/web/; \
	cp docs/open-flood-license.md build/web/OPEN-FLOOD-LICENSE.txt

# Run just the native-versus-Wasm32 parity suite against a fresh preview build. The suite compiles its own
# drivers, so it needs ALIEN_HOME in its environment and resolves the .exe spelling itself.
test-wasm-parity: check-toolchain build-web
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_wasm_parity.aln

# Serve the built Backend W Wasm32 browser preview locally on PORT (default 8080).
serve: build-web
	@echo "Serving build/web/ on http://127.0.0.1:$(PORT)/ (preview demo PIN: 1234)"
	python3 -m http.server "$(PORT)" --bind 127.0.0.1 --directory build/web

# Remove only the build areas this Makefile owns whole, rather than naming files one spelling at a time. That
# takes the preview and any compiler cache together with whatever plain or .exe helpers a build left inside
# them. The repository claims no temp area of its own, so nothing else is removed here: a foreign .tmp the
# repository never created stays for its owner, and any active parity run beneath it answers to its own
# ownership checks, never to this clean.
clean:
	rm -rf build .build_cache

# Run the whole suite: product tests, then every hygiene gate regression. Both shards are pinned so a PRODUCT_SHARD or
# GATE_SHARD left in the environment or on the command line cannot skip cases, and the timing tests never run beside
# the gate.
test:
	@$(MAKE) test-suite PRODUCT_SHARD=1/1
	@$(MAKE) test-gate GATE_SHARD=1/1

# One product shard, or every product suite by default. CI runs 1/2 and 2/2 on separate runners because the gate, the
# source checks and all of the product suites no longer fit one 45 minute job together. Timing every suite from a cold
# cache gave about 21 minutes of product work here before the orphan checker learned to trace the shards, with no hang.
# That tracing made the orphan suite itself the long one, and it can take over four minutes, but the split still follows
# measured cost rather than directory size: 1/2 takes the root suites with tests/security/ and tests/workers/, and 2/2
# takes tests/apk/, tests/ci/, tests/linux/ and tests/ui/, which leaves each side near eleven local minutes. The orphan
# checker traces both shards and fails when their union is not every suite exactly once, and a suite in a directory that
# neither side names fails both shards outright, so a new directory needs an assignment here in the same change.
# Every shard builds the web artifacts before any of its suites run. Shards run on
# separate runners, so a suite below tests/apk/ that reads build/web can't borrow what the root suites built
# somewhere else, and keeping the build in each shard costs far less than splitting a directory across shards.
# The shard never reaches the suites themselves, in the environment or through MAKEFLAGS. Suites that call this Makefile
# in a fixture (the subdirectory discovery and toolchain suffix tests) have to see the default, or they would judge a
# shard of their tiny tree instead of the recipe they mean to test. GNU Make puts only two spellings of a command line
# or GNUMAKEFLAGS assignment into MAKEOVERRIDES, because ::= arrives as := while += and ?= arrive with a plain =, so
# filtering those two covers every form that can name a shard, spaces around the operator included.
PRODUCT_SHARD ?= 1/1
unexport PRODUCT_SHARD
MAKEOVERRIDES := $(filter-out PRODUCT_SHARD=% PRODUCT_SHARD:=%,$(MAKEOVERRIDES))
PRODUCT_ROOT := $(if $(filter 1/1 1/2,$(PRODUCT_SHARD)),test-root-suites,build-web)

# Run the root suites first when this shard owns them, then discover suites one directory below tests/ in bytewise path
# order. A glob with no matches is harmless; any failing suite stops the recipe, and so does a shard this Makefile does
# not define, because guessing would skip suites quietly.
test-suite: $(PRODUCT_ROOT)
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	case "$(PRODUCT_SHARD)" in 1/1|1/2|2/2) ;; *) echo "[FAIL] PRODUCT_SHARD=$(PRODUCT_SHARD) is not 1/1, 1/2 or 2/2" >&2; exit 1 ;; esac; \
	export LC_ALL=C; \
	for suite in tests/*/test_*.aln; do \
		[ -f "$$suite" ] || continue; \
		case "$(PRODUCT_SHARD):$$suite" in \
			1/1:*) ;; \
			1/2:tests/security/*|1/2:tests/workers/*) ;; \
			2/2:tests/apk/*|2/2:tests/ci/*|2/2:tests/linux/*|2/2:tests/ui/*) ;; \
			1/2:tests/apk/*|1/2:tests/ci/*|1/2:tests/linux/*|1/2:tests/ui/*|2/2:tests/security/*|2/2:tests/workers/*) continue ;; \
			*) echo "[FAIL] $$suite is in a directory no product shard names; assign it in the Makefile" >&2; exit 1 ;; \
		esac; \
		ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" "$$suite"; \
	done

# Run P1-P4 verification gates, P1 frame-cost check, native-vs-Wasm32 RGBA parity, and app/HAL tests. The P5 harness
# runs only its in-process half here; its live QEMU half reports SKIP, so gate P5 itself has not passed.
# tools/scripts/check_no_orphan_tests.aln reads this recipe: list every tests/test_*.aln here, one plain run per line,
# except tests/test_anti_vendor.aln, which only test-gate runs.
test-root-suites: check-toolchain build-web
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p1_frame_cost.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p1_determinism.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p2_render.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p3_authority.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_shell_lock_fence.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p4_consent.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p5_boot_harness.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_authority_lifecycle.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_wasm_parity.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_replay.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_terminal.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_ime_gestures.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_ime_bounds.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_web_entry_bounds.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_gestures_bounds.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_shell_ime.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_web_preview_host.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_shell_a11y.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_short_screens.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_settings_notifications.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_settings_app.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_app_store.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_starter_apps.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_media.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_hal_a64.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_hal_a64_drivers.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_files_vfs.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_files_app.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_clock_cal.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_launcher_wm.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_launcher_security.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_sys_daemons.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_net_policy.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_p7_isolation.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_net_policy_lock.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_power_safety.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_comms.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_comms_recipient.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_browser.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_browser_bom.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_browser_lock.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_hal_linux.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_linux_init.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_linux_drivers.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_pkg_sandbox.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_keychain.aln; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_app_surface.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_bg_job_scheduler.aln; \
	ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_a11y.aln

# Run integration regressions for the hygiene gate in isolated temporary clones. Passing GATE_SHARD=K/N to make
# runs one slice. Slice 1 also runs the review rule and anti-vendor tests, so a full set of slices runs them once.
# Every slice first checks that no test suite is left out of the recipes above, of this one, or of CI.
GATE_SHARD = 1/1
test-gate: check-toolchain
	@set -eu; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tools/scripts/check_no_orphan_tests.aln; \
	case "$(GATE_SHARD)" in \
		1/*) "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tools/test_review_rule.aln "$$ah"; \
			ALIEN_HOME="$$ah" "$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --lib-dir . --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tests/test_anti_vendor.aln ;; \
	esac; \
	"$$ah/build/alien-run$(EXE)" --lib-dir "$$ah/lib" --cli "$$ah/build/alien$(EXE)" --compiler "$$ah/build/alien-compiler$(EXE)" tools/test_check_pre_push.aln "$$ah" --shard "$(GATE_SHARD)"

# Install immutable trusted pre-commit & pre-push hooks outside the working tree under
# `<git-common-dir>/alien-trusted-hooks.d/v-*` from committed INSTALL_HOOKS_REF along with pinned
# Alien binaries (`alien`, `alien-run`, `alien-fmt`, `alien-compiler`), `lib/`, pinned `ALIEN_REV`,
# and the trusted `tools/scripts/check_pre_push.aln` snapshot with the live self-test it needs (`0555`/`0444`).
# An `.exe` snapshot also carries one plain-named copy of the compiler under `compat/`: a gate landed before
# compiler forwarding calls the CLI without `--compiler`, and the pinned CLI then finds only a plain-named
# compiler beside itself or on PATH, so without that copy every valid change the old gate would reject while
# the new one passes. The hooks put that directory on PATH for the gate alone, so the transition push and the
# gate on main stay green together; no resolution in this change borrows from it.
# Refuses uncommitted hook/gate/ALIEN_REV edits, symlinked hook directories or toolchain files; never prunes live snapshots.
# The 0555/0444 pinning stays strict on every host. A missing or failing chmod fails the install, because
# quietly accepting a writable snapshot would weaken the protection the hooks exist to provide. Success
# under MSYS2 or Git Bash still proves only what that shell's chmod really did; it is not evidence that a
# native Windows snapshot is immutable, and nobody should read it as native Windows hook support.
install-hooks:
	@set -eu; \
	DIRTY="$$(git -c core.hooksPath=/dev/null status --porcelain --untracked-files=all -- .githooks tools/scripts/check_pre_push.aln tools/scripts/check_pre_push_live_test.aln tools/scripts/check_anti_vendor.aln ALIEN_REV)"; \
	if [ -n "$$DIRTY" ]; then \
		echo "[FAIL] install-hooks: uncommitted changes in .githooks/, tools/scripts/check_pre_push.aln, its live self-test, tools/scripts/check_anti_vendor.aln, or ALIEN_REV; commit them first" >&2; exit 1; \
	fi; \
	REF="$$(git -c core.hooksPath=/dev/null rev-parse --verify --end-of-options "$(INSTALL_HOOKS_REF)^{commit}")"; \
	PIN_REV="$$(git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:ALIEN_REV" | tr -d '[:space:]')"; \
	case "$$PIN_REV" in \
		""|*[!0-9a-f]*) echo "[FAIL] install-hooks: invalid ALIEN_REV in $${REF}:ALIEN_REV" >&2; exit 1 ;; \
	esac; \
	if [ "$${#PIN_REV}" -ne 40 ]; then \
		echo "[FAIL] install-hooks: invalid ALIEN_REV in $${REF}:ALIEN_REV" >&2; exit 1; \
	fi; \
	CDIR_RAW="$$(git rev-parse --git-common-dir)"; \
	if [ -L "$$CDIR_RAW" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked git common dir: $$CDIR_RAW" >&2; exit 1; \
	fi; \
	CDIR_L="$$(cd "$$CDIR_RAW" && pwd -L)"; \
	CDIR="$$(cd "$$CDIR_RAW" && pwd -P)"; \
	if [ "$$CDIR_L" != "$$CDIR" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked parent in git common dir: $$CDIR_L" >&2; exit 1; \
	fi; \
	if [ -L "$(ALIEN_HOME)" ] || [ ! -d "$(ALIEN_HOME)" ]; then \
		echo "[FAIL] install-hooks: refusing missing or symlinked ALIEN_HOME: $(ALIEN_HOME)" >&2; exit 1; \
	fi; \
	AH_L="$$(cd "$(ALIEN_HOME)" && pwd -L)"; \
	AH="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	if [ "$$AH_L" != "$$AH" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked parent in ALIEN_HOME: $$AH_L" >&2; exit 1; \
	fi; \
	if [ -L "$$AH/build" ] || [ -L "$$AH/lib" ] || [ ! -d "$$AH/lib" ]; then \
		echo "[FAIL] install-hooks: refusing missing or symlinked build/ or lib/ under $$AH" >&2; exit 1; \
	fi; \
	for b in alien$(EXE) alien-run$(EXE) alien-fmt$(EXE) alien-compiler$(EXE); do \
		if [ -L "$$AH/build/$$b" ] || [ ! -f "$$AH/build/$$b" ] || [ ! -x "$$AH/build/$$b" ]; then \
			echo "[FAIL] install-hooks: missing or symlinked binary $$AH/build/$$b" >&2; exit 1; \
		fi; \
	done; \
	if [ -n "$$(find "$$AH/lib" -type l 2>/dev/null)" ]; then \
		echo "[FAIL] install-hooks: refusing symlink inside $$AH/lib" >&2; exit 1; \
	fi; \
	if env -u GIT_DIR -u GIT_WORK_TREE git -C "$$AH" rev-parse --git-dir >/dev/null 2>&1; then \
		AH_REV="$$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$$AH" rev-parse --verify HEAD)"; \
		if [ "$$AH_REV" != "$$PIN_REV" ]; then \
			echo "[FAIL] install-hooks: $$AH is at $$AH_REV, expected $${REF}:ALIEN_REV ($$PIN_REV)" >&2; exit 1; \
		fi; \
		AH_ST="$$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$$AH" status --porcelain --untracked-files=all)"; \
		if [ -n "$$AH_ST" ]; then \
			echo "[FAIL] install-hooks: $$AH has local changes" >&2; exit 1; \
		fi; \
	fi; \
	VROOT="$$CDIR/alien-trusted-hooks.d"; \
	if [ -L "$$VROOT" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked hooks directory: $$VROOT" >&2; exit 1; \
	fi; \
	CUR_HP="$$(git config --includes --get core.hooksPath 2>/dev/null || true)"; \
	if [ -n "$$CUR_HP" ] && [ -L "$$CUR_HP" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked core.hooksPath: $$CUR_HP" >&2; exit 1; \
	fi; \
	if [ -L "$$CDIR/hooks" ] || [ -L "$$CDIR/hooks/pre-push" ] || [ -L "$$CDIR/hooks/pre-commit" ]; then \
		echo "[FAIL] install-hooks: refusing symlinked hook path under $$CDIR/hooks" >&2; exit 1; \
	fi; \
	mkdir -p "$$VROOT"; \
	if [ -L "$$VROOT" ] || [ -n "$$(find "$$VROOT" -type l 2>/dev/null)" ]; then \
		echo "[FAIL] install-hooks: refusing symlink under hooks directory: $$VROOT" >&2; exit 1; \
	fi; \
	STAGE="$$(mktemp -d "$$VROOT/stage-XXXXXXXX")"; \
	cleanup() { \
		if [ -n "$${STAGE:-}" ] && [ -d "$$STAGE" ]; then \
			chmod -R u+w "$$STAGE" 2>/dev/null || true; \
			rm -rf "$$STAGE"; \
			STAGE=""; \
		fi; \
	}; \
	on_sig() { cleanup; exit 130; }; \
	trap 'cleanup' EXIT; \
	trap 'on_sig' HUP INT TERM; \
	mkdir -p "$$STAGE/tools/scripts"; \
	git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:.githooks/pre-commit" > "$$STAGE/pre-commit"; \
	git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:.githooks/pre-push" > "$$STAGE/pre-push"; \
	git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:tools/scripts/check_pre_push.aln" > "$$STAGE/tools/scripts/check_pre_push.aln"; \
	if git -c core.attributesFile=/dev/null cat-file -e "$${REF}:tools/scripts/check_anti_vendor.aln" 2>/dev/null; then \
		git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:tools/scripts/check_anti_vendor.aln" > "$$STAGE/tools/scripts/check_anti_vendor.aln"; \
	fi; \
	if git -c core.attributesFile=/dev/null cat-file -e "$${REF}:tools/scripts/check_pre_push_live_test.aln" 2>/dev/null; then \
		git -c core.hooksPath=/dev/null -c core.attributesFile=/dev/null show "$${REF}:tools/scripts/check_pre_push_live_test.aln" > "$$STAGE/tools/scripts/check_pre_push_live_test.aln"; \
	fi; \
	printf '%s\n' "$$PIN_REV" > "$$STAGE/ALIEN_REV"; \
	for b in alien$(EXE) alien-run$(EXE) alien-fmt$(EXE) alien-compiler$(EXE); do \
		cp -f "$$AH/build/$$b" "$$STAGE/$$b"; \
	done; \
	cp -R -P "$$AH/lib" "$$STAGE/lib"; \
	if [ -n "$$(find "$$STAGE" -type l 2>/dev/null)" ]; then \
		echo "[FAIL] install-hooks: refusing symlink inside staged hook snapshot" >&2; exit 1; \
	fi; \
	chmod 0555 "$$STAGE/pre-commit" "$$STAGE/pre-push" "$$STAGE/alien-run$(EXE)" "$$STAGE/alien-fmt$(EXE)" "$$STAGE/alien$(EXE)" "$$STAGE/alien-compiler$(EXE)"; \
	if [ -n "$(EXE)" ]; then \
		mkdir -p "$$STAGE/compat"; \
		cp -f "$$AH/build/alien-compiler$(EXE)" "$$STAGE/compat/alien-compiler"; \
		chmod 0555 "$$STAGE/compat" "$$STAGE/compat/alien-compiler"; \
	fi; \
	chmod 0444 "$$STAGE/ALIEN_REV"; \
	find "$$STAGE/lib" "$$STAGE/tools" -type f -exec chmod 0444 {} +; \
	PATH="/usr/bin:/bin" ALIEN_SCRIPT_NO_CACHE=1 ALIEN_TRUSTED_BIN_DIR="$$STAGE" ALIEN_TRUSTED_RUN="$$STAGE/alien-run$(EXE)" \
		ALIEN_TRUSTED_FMT="$$STAGE/alien-fmt$(EXE)" ALIEN_TRUSTED_CLI="$$STAGE/alien$(EXE)" \
		ALIEN_TRUSTED_COMPILER="$$STAGE/alien-compiler$(EXE)" \
		"$$STAGE/alien-run$(EXE)" --lib-dir "$$STAGE/lib" --cli "$$STAGE/alien$(EXE)" --compiler "$$STAGE/alien-compiler$(EXE)" "$$STAGE/tools/scripts/check_pre_push.aln" --self-test >/dev/null; \
	find "$$STAGE/lib" "$$STAGE/tools" -depth -type d -exec chmod 0555 {} +; \
	chmod 0555 "$$STAGE"; \
	VDIR="$$(mktemp -d "$$VROOT/v-XXXXXXXX")"; \
	rmdir "$$VDIR"; \
	mv "$$STAGE" "$$VDIR"; \
	STAGE=""; \
	if [ "$$(git config --bool --get extensions.worktreeConfig 2>/dev/null || echo false)" = "true" ]; then \
		CFG_ARG="--worktree"; \
		SCOPE=" (worktree config)"; \
	else \
		CFG_ARG="--local"; \
		SCOPE=""; \
	fi; \
	n=0; \
	until git config "$$CFG_ARG" core.hooksPath "$$VDIR" 2>/dev/null; do \
		n=$$((n + 1)); \
		if [ "$$n" -ge 40 ]; then git config "$$CFG_ARG" core.hooksPath "$$VDIR"; fi; \
		sleep 0.05; \
	done; \
	EFF="$$(git config --includes --get core.hooksPath 2>/dev/null || true)"; \
	if [ "$$EFF" != "$$VDIR" ]; then \
		echo "[FAIL] install-hooks: effective core.hooksPath ('$$EFF') does not match installed '$$VDIR'" >&2; \
		exit 1; \
	fi; \
	echo "[OK] Installed and verified immutable trusted hooks + toolchain in $$VDIR$$SCOPE"

# The gate runs from the working tree, so that tree must be readable, clean and match HEAD.
check-clean:
	@set -e; st=$$(git status --porcelain --untracked-files=all); \
	test -z "$$st" || { echo "[FAIL] commit or remove local changes first"; exit 1; }
	@set -e; h1=$$(git rev-parse --verify "$(HEAD)^{commit}"); h2=$$(git rev-parse --verify HEAD); \
	test "$$h1" = "$$h2" || { echo "[FAIL] HEAD=$(HEAD) does not match the checked-out commit; check it out first"; exit 1; }

# Refuse a toolchain that is not the pinned one or has local changes.
# Resolves ALIEN_HOME to a canonical absolute path and clears GIT_DIR/GIT_WORK_TREE so linked worktrees inspect ALIEN_HOME itself.
check-toolchain:
	@set -eu; \
	test -d "$(ALIEN_HOME)" || { echo "[FAIL] ALIEN_HOME directory not found: $(ALIEN_HOME)"; exit 1; }; \
	ah="$$(cd "$(ALIEN_HOME)" && pwd -P)"; \
	test -x "$$ah/build/alien-run$(EXE)" || { echo "[FAIL] no built alien-run$(EXE) at $$ah"; exit 1; }; \
	test -x "$$ah/build/alien-fmt$(EXE)" || { echo "[FAIL] no built alien-fmt$(EXE) at $$ah"; exit 1; }; \
	test -x "$$ah/build/alien$(EXE)" || { echo "[FAIL] no built alien$(EXE) CLI at $$ah"; exit 1; }; \
	test -x "$$ah/build/alien-compiler$(EXE)" || { echo "[FAIL] no built alien-compiler$(EXE) at $$ah"; exit 1; }; \
	test -d "$$ah/lib" || { echo "[FAIL] no Alien stdlib lib/ at $$ah"; exit 1; }; \
	rev=$$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$$ah" rev-parse --verify HEAD); \
	want=$$(tr -d '[:space:]' < ALIEN_REV); \
	test "$$rev" = "$$want" || { echo "[FAIL] $$ah is not at ALIEN_REV"; exit 1; }; \
	st=$$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$$ah" status --porcelain --untracked-files=all); \
	test -z "$$st" || { echo "[FAIL] $$ah has local changes"; exit 1; }
