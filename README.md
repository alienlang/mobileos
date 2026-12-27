# AlienMobile OS

A mobile operating system designed around capabilities, written in [Alien](https://github.com/alienlang/alien).

**Status: Milestone 1a foundation preview.** The pure-Alien (`--caps none`) mobile core, AMHAL-1 protocol codec,
authority and consent adapter (reusing upstream `os.consent_state` and `os.ui_access`), 32-bit RGBA software compositor
(reusing upstream `os.ui_font`), and Backend W Wasm32 browser preview are implemented. The preview runs Clock,
Calculator, Notes, and Settings. Terminal, the Mobile AlienBrowser app, the on-screen keyboard, and multi-touch
gesture handling have implementations and tests. Wiring them into the preview shell is pending.

Host tests cover headless frame cost, replay, decoding, and consent. Live browser presentation and phone-class
scanout are unverified. The Linux and bare-metal AArch64 adapters have host tests. Their QEMU boot gates (P5 and P6)
still need emulator runs. P7 isolation testing is in progress. See the [architecture](docs/ARCHITECTURE.md).

## The idea

The goal is one phone userspace, written in pure Alien, on three hosts:

- **Bare metal (Backend A):** the AlienOS microkernel, with no Linux. First target: QEMU AArch64.
- **Real phones (Backend B):** a Linux kernel for drivers and process isolation, with no Android userspace.
- **Browser (Backend W):** the same userspace compiled to WebAssembly (`wasm32-unknown-unknown`, zero imports).

The capability design gives apps no ambient authority. Capability access requires an attested, dwell-checked user
consent decision bound to focus and session epochs, `present-gen`, SHA-256 `content-digest`, and atomic per-source
completeness watermarks. The shell owns the system status strip and prompt.

## Milestone 1a foundation layout

- `core/amhal.aln`: AMHAL-1 canonical little-endian framing and per-opcode decoders, overflow-safe `1/256`
  round-half-even touch coordinates, atomic `(time, seq)` per-source completeness watermarks with idle-source
  heartbeat, `0xFF202020` pixel-buffer masking, and deterministic RGBA surface hashing.
- `core/authority.aln`: Thin MobileOS authority and consent adapter reusing upstream `os.consent_state` and
  `os.ui_access` with salted SHA-256 PIN verification and retry lockout, grant-derived multi-service revocation
  barriers bound to `barrier-gen`, prompt-scoped SHA-256 `content-digest` and `present-gen`, `PendingDecision`
  heartbeat completion, `LIFE-ONCE` atomic consumption, and authenticated `accessible-activate`.
- `core/raster.aln`: Pure-Alien 32-bit RGBA software rasterizer with explicit bounds guards reusing upstream
  `os.ui_font`.
- `core/shell.aln`: Pure `shell-step`, `shell-step-wire`, and `shell-render` with isolated PIN contact ownership,
  replay recording off by default, static prompt pixels, and complete canonical replay state hashing.
- `apps/`: Pure `--caps none` app modules. The preview uses `clock.aln`, `calc.aln`, `notes.aln`, and `settings.aln`.
  Terminal and Mobile AlienBrowser have standalone tests.
- `core/ime.aln` and `core/gestures.aln`: System keyboard and multi-touch gesture logic with standalone host
  and Wasm32 parity tests.
- `hal/web/`: Zero-import Wasm32 entry (`wasm_entry.aln`) exposing `ShellCmd` queues and minimal browser preview host
  (`index.html`, `app.mjs`, `style.css`). The separate `wasm_ime_gestures.aln` entry serves parity tests.
- `hal/linux/` and `hal/a64/`: Linux loopback and AArch64 VirtIO adapters with host tests.
- `tests/`: P1 headless frame-cost, P2 render and mask checks and native-vs-Wasm32 replay parity over the full
  1,152,000-byte RGBA frame, P3 decoder mutations, and P4 consent exact-code and property tests. The authority and
  lock-fence suite covers additional shell regressions.

## Plan

1. Browser preview: lock screen, launcher, permission prompts and first apps.
2. The same userspace on a Linux kernel in QEMU, then on open phone hardware.
3. The same userspace on the AlienOS microkernel.

See the [architecture](docs/ARCHITECTURE.md) for details, risks and test gates.

## Development

You need an Alien checkout built at the commit in `ALIEN_REV`:

```sh
make test ALIEN_HOME=/path/to/alien
make build-web ALIEN_HOME=/path/to/alien
make serve ALIEN_HOME=/path/to/alien
make check ALIEN_HOME=/path/to/alien
make test-gate ALIEN_HOME=/path/to/alien
make install-hooks ALIEN_HOME=/path/to/alien
```

- `make build-web` compiles `hal/web/wasm_entry.aln` to `build/web/mobileos.wasm` and copies the browser preview files
  into `build/web/`. Run `make serve` (or serve `build/web/` with any static HTTP server) and unlock with preview demo
  PIN `1234`. Run `make clean` to remove `build/`.
- `make test` runs P1 frame-cost (360 x 800 native and headless Wasm32), P1-P4 verification gates, the full
  1,152,000-byte native-vs-Wasm32 RGBA SHA-256 parity check, and the hygiene gate integration regression suite.
- `make check` verifies the commits you have not pushed (or the whole history when nothing is ahead of `origin/main`),
  enforcing formatting, `--caps none` compilation on `core/` and `apps/`, Wasm32 library compilation on
  `hal/web/*.aln`, full compilation on all `.aln` and `.als` sources, and the commit hygiene gate. The commit rules run
  once before anything compiles, so a bad trailer fails in seconds; that `[QUICK]` step is not a pass of `make check`.
  The Makefile refuses `make -i`, which would report failed checks as passed, and `MAKEFLAGS=...` or `GNUMAKEFLAGS=...`
  on the command line, which could hide it.
- `make install-hooks` installs immutable trusted Git `pre-commit` and `pre-push` hooks (with pinned Alien toolchain
  binaries) outside the working tree under `<git-common-dir>/alien-trusted-hooks.d/v-*`.
- `make test-suite` runs everything in `make test` except the gate regressions.
- `make test-gate` runs the hygiene gate's integration regression suite directly. It is slow, so `GATE_SHARD=K/N`
  runs one slice; CI runs all slices in parallel.

## License

[MIT](LICENSE)
