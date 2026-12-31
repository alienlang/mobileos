<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/mobileos-banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/mobileos-banner-light.svg">
    <img alt="AlienMobile OS: Capability-First Pure-Alien Mobile OS" src="docs/assets/mobileos-banner-light.svg" width="680">
  </picture>
</p>

# AlienMobile OS

A mobile operating system designed around capabilities, written in [Alien](https://github.com/alienlang/alien).

> **Try the Live Wasm32 Preview:** **[https://alienlang.github.io/mobileos/](https://alienlang.github.io/mobileos/)** (demo PIN: `1234`, zero server, compiled to `wasm32-unknown-unknown` with zero host imports).

**Status: Milestone 1a foundation preview, in progress.** The mobile core is pure Alien (`--caps none`, no host
capabilities) and runs as a browser preview compiled to Wasm32. The preview features the Alien Obsidian visual theme,
fixed-point 60 Hz transition animations and interactive swipe gestures, a lock screen with PIN entry, a launcher,
dwell-animated permission prompts, Clock and Calendar in trusted local time, Calculator, Notes (with an on-screen
keyboard), Settings with Display, Privacy, Sound and About, and
**Alien Arcade** with playable **Plasma Rift 2D HDR** and **Hyperion 3D**.

The standalone multi-window launcher, Mobile AlienBrowser, Comms, Media and Camera, VT100 Terminal, Files, the
alarms and timers of Clock and Calendar, and App Store modules each render full `360 x 800` RGBA surfaces and have their own
product test suites, though they are not yet wired into the single `hal/web/` preview shell.

Not verified or not built yet:

- Live browser presentation and phone-class scanout are not measured. The frame-cost test reports them as `[SKIP]`.
- The Linux and AArch64 HAL adapters are tested on a host with simulated devices. Linux has a host-tested PID 1
  planner and supervisor, but live device access, bare-metal integration and the QEMU boot harness are unverified.
- Gates P5 and P6 (QEMU boot) are not implemented. Gate P7 has an in-process isolation harness (see
  docs/ARCHITECTURE.md Section 8.1), but live hostile-app process isolation on device or emulator is still open.

See the [architecture](docs/ARCHITECTURE.md) for the design, the gates and their status, or jump into the UI subsystem
guides below.

## Visual Showcase

### Interactive Wasm32 Browser Preview ([Launch Live Demo](https://alienlang.github.io/mobileos/))

Recorded directly from `hal/web/index.html` running `mobileos.wasm` (`wasm32-unknown-unknown`, zero imports, raw
`putImageData` blitting): unlocking with PIN `1234`, Calculator (`42 * 7 = 294`), left-edge swipe-back gesture,
dwell-gated capability prompt (`GRANTS 0 -> GRANTS 1`), launching **Alien Arcade** (`Plasma Rift 2D` and
`Hyperion 3D`), bottom pill swipe-up return, and Immediate Lock.

<p>
  <img alt="AlienMobile OS live Wasm32 browser preview recording" src="docs/assets/mobileos-wasm-preview.gif" width="600">
</p>

### A Real Android Game, Side by Side

Open Flood 1.0.0 by GunshipPenguin (Rhys RE) runs in the preview from a signed Android APK, verified against a pinned
signer and given no grants or Wasm imports. The recording below gives the same APK the same starting clock and eight
moves on an Android 11 emulator and in `apk.wasm`, so the 18 x 18 boards stay in step while each system draws its own
chrome. This is a disclosed adaptation rather than the published APK: the game logic stays upstream, while the settings
and info screens are absent and end-of-game dialogs become a status line. The
[APK guide](docs/android-apk-transpilation.md#open-flood-a-real-game) records the exact revision, license, build and
remaining refusals.

<p>
  <img alt="The same Open Flood game on an Android 11 emulator and in MobileOS Wasm32" src="docs/assets/mobileos-open-flood.gif" width="680">
</p>

### Playable Mobile Games on AlienMobile OS (Plasma Rift 2D HDR + Hyperion 3D)

Pure `--caps none` mobile games built directly on upstream `alienlang/alien` `game.core`, `game.draw`, and `game.math3d`
and rasterized at 60 Hz into the MobileOS `360 x 800` RGBA compositor: **Plasma Rift 2D** (multi-layer aurora waves,
rotating crystal drones with additive HDR halos, plasma bolts) and **Hyperion 3D** (3D perspective megastructure canyon
pillars, glowing octagonal warp gates, twin-ion starfighter, turbo boost). See
[docs/arcade-and-games.md](docs/arcade-and-games.md).

<p>
  <img alt="AlienMobile OS Arcade playing Plasma Rift 2D HDR and Hyperion 3D live in the phone bezel" src="docs/assets/mobileos-games-showcase.gif" width="360">
</p>

### Alien Theme, Transitions and Interactive Gestures

Deterministic fixed-point (`0..1024`) transitions and live touch gestures running in pure Alien (`core/theme.aln` +
`core/motion.aln`): wrong-PIN damped shake, Lock-to-Home unlock slide, left-edge swipe-back `<` chevron, top Quick
Status shade pull-down, 500 ms dwell countdown bar below the static attested consent card, and bottom gesture pill
swipe-up. See [docs/design-and-motion.md](docs/design-and-motion.md).

<p>
  <img alt="AlienMobile OS transitions, gestures, Quick Status shade and dwell animation" src="docs/assets/mobileos-gestures-transitions.gif" width="360">
</p>

### Full OS App and Compositor Tour (Pure-Alien `360 x 800` RGBA)

Rendered directly from the pure-Alien `--caps none` app surfaces through `core/raster.aln` (`os.raster_2d` +
`os.ui_font`): Lock Screen, Multi-Window Launcher and Split-Screen WM, Trusted System Overlay, Mobile AlienBrowser,
Comms, Media and simulated Camera with presentation-gated privacy indicator, VT100 Terminal, Capability-Scoped Files
Manager, Clock and Calendar, Signed Sandbox App Store, and Tabbed Settings.

<p>
  <img alt="AlienMobile OS full OS app and compositor showcase tour" src="docs/assets/mobileos-os-tour.gif" width="380">
</p>

## Documentation

- [Architecture, Gates and Upstream Boundaries](docs/ARCHITECTURE.md): system layers, AMHAL-1 protocol, capability
  prompts, HAL backends, verification gates, and upstream `alienlang/alien` delegation map.
- [Alien Design System, Transitions and Gestures](docs/design-and-motion.md): Alien Obsidian + Bioluminescent Teal
  theme tokens (`core/theme.aln`), deterministic fixed-point easing (`core/motion.aln`), and live interactive swipe
  gestures (with focused showcase GIF).
- [Alien Arcade: 2D HDR and 3D Mobile Games](docs/arcade-and-games.md): playable **Plasma Rift 2D** and **Hyperion 3D**
  built on upstream `game.core`, `game.draw`, and `game.math3d` (with focused gameplay GIF).
- [Shell, Multi-Window Launcher, IME and Gestures](docs/launcher-wm-and-shell.md): lock screen PIN isolation,
  permission prompt dwell enforcement, window manager split-screen and trusted system overlays, software rasterizer,
  and on-screen keyboard (with focused showcase GIF).
- [Browser, Comms and Media Apps](docs/apps-browser-comms-media.md): Mobile AlienBrowser (`html5` / `doc.markdown`),
  encrypted local Comms messaging (`os.comms_store`), and audio synthesizer plus presentation-gated simulated Camera
  (`os.media*`, with focused showcase GIF).
- [Terminal, Files, Clock/Calendar, App Store and Settings](docs/apps-productivity-and-system.md): VT100 shell
  (`os.vt100`), capability-scoped VFS Files explorer with hex viewer, Calendar month grid and agenda, signed package
  sandbox App Store, and tabbed System Settings (with focused showcase GIF).

## The idea

The goal is one phone userspace, written in pure Alien, on three hosts:

- **Browser (Backend W):** compiled to WebAssembly (`wasm32-unknown-unknown`, zero imports) and published live at
  [https://alienlang.github.io/mobileos/](https://alienlang.github.io/mobileos/). This is the only host that runs the
  shell for a user today.
- **Real phones (Backend B):** a Linux kernel for drivers and process isolation, with no Android userspace. Today this
  is `hal/linux/`: DRM/KMS, evdev and ALSA adapters that drive the shell in a host-tested loopback.
- **Bare metal (Backend A):** the AlienOS microkernel, with no Linux. First target: QEMU AArch64. Today this is
  `hal/a64/`: a host-tested VirtIO adapter.

The capability design gives apps no ambient authority. A capability needs a user decision on a prompt that the display
has confirmed and that stayed visible for a minimum time. The decision is bound to the focus and session epochs, the
prompt's `present-gen` (presentation version counter) and `content-digest` (SHA-256 hash of the prompt's details and
geometry), and complete event records from every trusted source. The shell owns the system status strip and the
prompt.

## Layout

- `core/amhal.aln`: AMHAL-1 (version 1 of the message protocol between userspace and its host backend). It defines
  little-endian frames with per-opcode bounds, decoders for the messages in use, touch coordinates in 1/256
  density-independent pixels, and per-source completeness watermarks.
- `core/authority.aln`: consent, grants, PIN check with retry lockout, revocation barriers, and the shared lock rule
  `lock-fenced?`.
- `core/raster.aln`: 32-bit RGBA software rasterizer with bounds checks and `0xFF202020` replay masking.
- `core/shell.aln`: the shell reducer (`shell-step`, `shell-step-wire`), its display list and its accessibility tree.
  Replay recording is off by default.
- Other `core/` modules: accessibility, calendar, keyboard, gestures, notifications, window management, virtual file
  system, keychain, message store, network policy, power and thermal policy, and package sandbox.
- `apps/`: pure `--caps none` app modules. The preview uses `clock.aln`, `clock_shell.aln`, `clock_cal.aln`, `calc.aln`, `notes.aln` and `settings.aln`.
  Standalone: App Store, Mobile AlienBrowser, the alarms and timers of Clock and Calendar, communications, Files, launcher and window manager,
  media and Terminal.
- `hal/web/`: the Wasm32 shell entry (`wasm_entry.aln`), the lazily loaded Open Flood entry (`wasm_apk.aln`), the
  preview page (`index.html`, `app.mjs`, `style.css`), and `wasm_ime_gestures.aln`, used only by parity tests.
- `hal/linux/` and `hal/a64/`: the Linux and AArch64 adapters.
- `docs/`: architecture and subsystem UI guides, plus brand icons (`docs/assets/mobileos-logo-light.svg`,
  `docs/assets/mobileos-logo-dark.svg`), banners, and animated showcase GIFs under `docs/assets/`.
- `tests/`: product tests. `tools/`: the commit hygiene gate and its tests.

### Built on upstream Alien

MobileOS imports Alien libraries at the commit in `ALIEN_REV` and does not copy them. These modules build on upstream
`os.*` libraries:

- `core/a11y.aln`: `os.a11y`
- `core/authority.aln`: `os.consent_state`, `os.ui_access`
- `core/calendar_math.aln`: `os.calendar`
- `core/gestures.aln`: `os.gestures`
- `core/ime.aln`: `os.ime`
- `core/net_policy.aln`: `os.net_policy`
- `core/notifications.aln`: `os.notifications`
- `core/pkg_sandbox.aln`: `os.pkg_sandbox`, `os.pkg_install`, `os.boot_codec`
- `core/power_thermal.aln`: `os.power_thermal`
- `core/raster.aln`: `os.raster_2d`, `os.ui_font`
- `core/shell.aln`: `os.consent_state`
- `core/vfs.aln`: `os.vfs` (path rules only)
- `core/window_mgr.aln`: `os.widget_host`
- `hal/linux/init_linux.aln`: `os.init`
- `apps/media.aln`: `os.access`, `os.media`, `os.media_ops`, `os.media_session`, `os.media_sm`
- `apps/terminal.aln`: `os.vt100`

`apps/browser.aln` uses the upstream `browser.*`, `html5` and `doc.markdown*` libraries. The
[architecture](docs/ARCHITECTURE.md) says what each module keeps local and which modules are still fully local.

## Plan

1. **M1a, browser preview (in progress):** lock screen, launcher, permission prompts and first apps. Gates P1 (frame
   cost, headless at 360 x 800), P2 (replay parity on x86-64 and Wasm32), P3 (message decoding) and P4 (consent) have
   tests. Gestures, Terminal and Mobile AlienBrowser are not connected to the preview yet.
2. **M1b, Linux:** the same userspace on a Linux kernel in QEMU, then on open phone hardware. The HAL adapters and
   PID 1 planner and supervisor have host tests, not live boot evidence.
3. **M1c, bare metal:** the same userspace on the AlienOS microkernel. Only the host-tested adapter exists.

## Development

You need an Alien checkout built at the commit in `ALIEN_REV`, without local changes. The tests also need Node.js, and
`make serve` needs Python 3.

```sh
make build-web ALIEN_HOME=/path/to/alien
make serve ALIEN_HOME=/path/to/alien
make test-suite ALIEN_HOME=/path/to/alien
make test-gate ALIEN_HOME=/path/to/alien
make test ALIEN_HOME=/path/to/alien
make check ALIEN_HOME=/path/to/alien
make install-hooks ALIEN_HOME=/path/to/alien
```

- `make build-web` writes the preview shell (`mobileos.wasm`), the keyboard and gesture parity module
  (`ime_gestures.wasm`), Open Flood (`apk.wasm`) and the page files to `build/web/`. `make clean` removes only `build/` and
  `.build_cache/`, stale plain and `.exe` helpers included. It removes nothing else, so a foreign `.tmp`
  the repository never claimed keeps whatever its owner left there.
- `make test-wasm-parity` builds the preview and runs just the native-versus-Wasm32 parity suite.
- `make serve` builds the preview and serves it on `http://127.0.0.1:8080/` (set `PORT` to change the port). Unlock with
  the demo PIN `1234`.
- `make test-suite` builds the preview and runs the P1 to P4 gate tests and the shell, app, core and HAL tests listed
  in `Makefile`. The native-vs-Wasm32 parity checks compare full 360 x 800 RGBA frame digests.
  A new `tests/test_*.aln` has to be added to `test-root-suites` in `Makefile`. The one exception is
  `tests/test_anti_vendor.aln`, which only `make test-gate` runs. Suites one directory deeper are found without that.
  `PRODUCT_SHARD=1/2` or `2/2` runs the half of the product suites that CI gives one runner, split by measured cost in
  `Makefile`. The default still runs everything, and a directory that neither half names fails both halves rather
  than dropping its suites.
- `make test-gate` runs the tests of the hygiene gate itself. It is slow, so `GATE_SHARD=K/N` runs one slice. Every
  slice first runs `tools/scripts/check_no_orphan_tests.aln`, which fails when a test suite exists that nothing runs or
  whose failure would go unnoticed.
- `make test` runs `make test-suite`, then all of `make test-gate`.
- `make check` is the check to run before a push. It does not run the product tests or the gate regression suite.
  It needs a clean working tree, and then:
  - checks the commit rules first, so a bad message fails in seconds. That `[QUICK]` step is not a pass of `make check`;
  - checks the format of every committed `.aln` and `.als` source. It compile-checks `.aln` files for the host
    (`core/` and `apps/` with `--caps none`), except `hal/web/`, which it checks as Wasm32 libraries. It compiles
    `.als` files for `aarch64-none`;
  - runs the gate's own self-test, then runs the full gate on the commits that are not on `origin/main` (or on the
    whole history when there are none). Every branch answers to the same commit rules, and a public commit
    records no review: the gate refuses `Reviewed-By:`, `Author-Families:` and `Provider-Block-Fallback:`
    anywhere in the message, in the trailer block or the body.
- The Makefile refuses `make -i`, which would report failed checks as passed, and `MAKEFLAGS=...` or `GNUMAKEFLAGS=...`
  on the command line, which could hide it.
- `make install-hooks` installs read-only `pre-commit` and `pre-push` hooks, with a pinned copy of the gate and the
  Alien toolchain, outside the working tree under `<git-common-dir>/alien-trusted-hooks.d/v-*`.

The build carries `.exe` toolchain suffix and Wasm32 parity portability groundwork, and that scope is narrower
than Windows support. The Makefile, both hooks, the pre-push gate and its library lookup, the orphan checker and
the parity suite all resolve one suffix from the four Alien programs that are present, so a lone spelling works
on either host, `Windows_NT` breaks a tie towards `.exe`, and a partial or mixed layout keeps its gap instead of
borrowing a program. The parity suite also finds `node.exe` through a quoted, semicolon-separated Windows `PATH`
and handles its temporary directories through the Alien runtime, refusing a linked root and never following a
link inside one.

Everything around that groundwork is still POSIX. The recipes and hooks need POSIX make, a POSIX shell and tools
such as `mktemp`, `find`, `xargs` and `chmod` from MSYS2 or Git Bash, the product suites beyond parity still make
their own POSIX assumptions, and CI builds and runs a plain toolchain on Linux. Hook installation fails closed
when `chmod` is missing or fails, because a writable snapshot is not protection worth accepting quietly, but a
successful `chmod` under MSYS2 or Git Bash still proves only what that shell really did. Nobody has proven the
pinned `ALIEN_REV` running the hooks or the full gates as a native Windows toolchain, so nobody should read any
of this as end-to-end native Windows support yet.

### CI

- `.github/workflows/ci.yml` runs on pull requests to `main` and pushes to `main`. The gate on the commit range and
  `make check-sources` each have a job of their own, because together with the product suites they outgrew one job
  limit. Two parallel jobs each run one `PRODUCT_SHARD` of `make test-suite`, and two more each run one slice of
  `make test-gate`. A final job passes only when all of them succeed.
- `.github/workflows/pre-push-gate.yml` runs on pull requests to `main`. It takes the gate from the base commit and
  reads the proposed commits as data, so a pull request cannot change the gate that judges it there.
- `.github/workflows/pages.yml` builds `build/web/` with the pinned `ALIEN_REV` toolchain, verifies zero Wasm32
  imports on all three modules, and publishes the live preview to [GitHub Pages](https://alienlang.github.io/mobileos/).
- `.github/workflows/sync-alien-rev.yml` runs daily and on request. When there is a newer upstream Alien revision to
  sync, it builds and validates it with `make check-sources` and `make test-suite`. If validation passes, it opens or
  updates a pull request to move `ALIEN_REV`; if validation fails, it opens or updates an issue. It changes nothing
  when the pin is already current or the same revision already has an open sync pull request.

## License

[MIT](LICENSE)
