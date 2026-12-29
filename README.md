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
capabilities) and runs as a browser preview compiled to Wasm32. The preview has a lock screen with PIN entry, a
launcher, permission prompts, and four apps: Clock, Calculator, Notes (with an on-screen keyboard) and a basic
Settings view.

The standalone multi-window launcher, Mobile AlienBrowser, Comms, Media and Camera, VT100 Terminal, Files, Clock and
Calendar, App Store, and full tabbed Settings modules each render full `360 x 800` RGBA surfaces and have their own
product test suites, though they are not yet wired into the single `hal/web/` preview shell.

Not verified or not built yet:

- Live browser presentation and phone-class scanout are not measured. The frame-cost test reports them as `[SKIP]`.
- The Linux and AArch64 HAL adapters are tested on a host with simulated devices. Linux has a host-tested PID 1
  planner and supervisor, but live device access, bare-metal integration and the QEMU boot harness are unverified.
- Gates P5 and P6 (QEMU boot) and P7 (hostile-app isolation) are not implemented. Current isolation checks exercise
  in-process policy only.

See the [architecture](docs/ARCHITECTURE.md) for the design, the gates and their status, or jump into the UI subsystem
guides below.

## Visual Showcase

### Interactive Wasm32 Browser Preview ([Launch Live Demo](https://alienlang.github.io/mobileos/))

Recorded directly from `hal/web/index.html` running `mobileos.wasm` (`wasm32-unknown-unknown`, zero imports, raw
`putImageData` blitting): unlocking with PIN `1234`, running Calculator (`42 * 7 = 294`), editing Notes with the
pure-Alien on-screen IME keyboard, approving a 500 ms dwell-gated capability prompt (`GRANTS 0 -> GRANTS 1`), viewing
Settings, and triggering Immediate Lock.

<p>
  <img alt="AlienMobile OS live Wasm32 browser preview recording" src="docs/assets/mobileos-wasm-preview.gif" width="640">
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
- `apps/`: pure `--caps none` app modules. The preview uses `clock.aln`, `calc.aln`, `notes.aln` and `settings.aln`.
  Standalone: App Store, Mobile AlienBrowser, Clock and Calendar, communications, Files, launcher and window manager,
  media, Terminal, and the full tabbed Settings app.
- `hal/web/`: the Wasm32 entry (`wasm_entry.aln`), the preview page (`index.html`, `app.mjs`, `style.css`), and
  `wasm_ime_gestures.aln`, a second entry used only by parity tests.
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
  (`ime_gestures.wasm`) and the page files to `build/web/`. `make clean` removes `build/`.
- `make serve` builds the preview and serves it on `http://127.0.0.1:8080/` (set `PORT` to change the port). Unlock with
  the demo PIN `1234`.
- `make test-suite` builds the preview and runs the P1 to P4 gate tests and the shell, app, core and HAL tests listed
  in `Makefile`. The native-vs-Wasm32 parity checks compare full 360 x 800 RGBA frame digests.
- `make test-gate` runs the tests of the hygiene gate itself. It is slow, so `GATE_SHARD=K/N` runs one slice.
- `make test` runs `make test-suite`, then all of `make test-gate`.
- `make check` is the check to run before a push. It does not run the product tests or the gate regression suite.
  It needs a clean working tree, and then:
  - checks the commit rules first, so a bad trailer fails in seconds. That `[QUICK]` step is not a pass of `make check`;
  - checks the format of every committed `.aln` and `.als` source. It compile-checks `.aln` files for the host
    (`core/` and `apps/` with `--caps none`), except `hal/web/`, which it checks as Wasm32 libraries. It compiles
    `.als` files for `aarch64-none`;
  - runs the gate's own self-test, then runs the full gate on the commits that are not on `origin/main` (or on the
    whole history when there are none). On a branch other than `main` it does not ask for review trailers.
- The Makefile refuses `make -i`, which would report failed checks as passed, and `MAKEFLAGS=...` or `GNUMAKEFLAGS=...`
  on the command line, which could hide it.
- `make install-hooks` installs read-only `pre-commit` and `pre-push` hooks, with a pinned copy of the gate and the
  Alien toolchain, outside the working tree under `<git-common-dir>/alien-trusted-hooks.d/v-*`.

### CI

- `.github/workflows/ci.yml` runs on pull requests to `main` and pushes to `main`. One job runs the gate on the commit
  range, `make check-sources` and `make test-suite`. Two parallel jobs each run one slice of `make test-gate`. A final
  job passes only when all of them succeed.
- `.github/workflows/pre-push-gate.yml` runs on pull requests to `main`. It takes the gate from the base commit and
  reads the proposed commits as data, so a pull request cannot change the gate that judges it there.
- `.github/workflows/pages.yml` builds `build/web/` with the pinned `ALIEN_REV` toolchain, verifies zero Wasm32
  imports on both modules, and publishes the live preview to [GitHub Pages](https://alienlang.github.io/mobileos/).
- `.github/workflows/sync-alien-rev.yml` runs daily and on request. When there is a newer upstream Alien revision to
  sync, it builds and validates it with `make check-sources` and `make test-suite`. If validation passes, it opens or
  updates a pull request to move `ALIEN_REV`; if validation fails, it opens or updates an issue. It changes nothing
  when the pin is already current or the same revision already has an open sync pull request.

## License

[MIT](LICENSE)
