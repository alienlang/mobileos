# Changelog

All notable changes to `alienlang/mobileos` are documented in this file.
Dates follow `America/Los_Angeles` (PT) to match `alienlang/alien/docs/changelog/` so cross-repo release notes can deep-link directly to `#2026-12-27`, `#2026-12-28`, and `#2026-12-29`.

## Unreleased

- Track 1 isolated multi-app shell: added the pure-Alien isolated app capability broker (`core/app_broker.aln`), admitted all six isolated worker apps to `core/authority` focus and consent, and blocked `GET` and `INSTALL` UI affordances for reserved system app IDs in `app_store`.
- Track 2 Linux PAL and hardware-boundary policies: added pure-Alien dm-verity rootfs integrity (`hal/linux/dm_verity_rootfs_policy.aln`), biometric lockout (`hal/linux/biometric_lockout_policy.aln`), encrypted backup and verified restore (`hal/linux/backup_transfer_policy.aln`), USB debugging host-key authentication (`hal/linux/usb_debug_auth_policy.aln`), `KEY_POWER` press/hold/multi-device handling (`hal/linux/power_button.aln`), hardened atomic double-buffered `/data` persistence, and hardened DRM, single-device evdev, and ALSA bridge codecs with fault tests.
- Gates: restored `--caps none` enforcement for `core/` and `apps/` in `make check-sources`.

## 2026-12-29

- AlienDroid-Lite Step 1: added the pure-Alien APK, AXML, and DEX ahead-of-time transpiler and runner.
- UI, motion, and web preview: added the Alien Obsidian UI theme, 60 Hz motion and gesture handling, playable 2D and 3D Arcade, standalone app-surface v1 encoders across Terminal, Files, Settings, Clock, Calendar, and Browser, exact 30-second touch PIN lockout during shake animations, and GitHub Pages web-preview deployment with visual documentation and guides.
- Security and policy modules: added TLS floor, per-app SPKI pin, and HSTS policy (`core/tls_pin_policy.aln`), closed 13-key settings schema (`core/settings_schema_policy.aln`), `sys`/`sys.*` package ID refusal at install, `os.keychain` binding in `core/keychain`, zero-secret emergency and recovery screen, monotonic clock anchor, boot-entropy and `hwrng` health gate, NFC tap privacy, IIO sensor privacy, factory-reset wipe, and loop/squashfs package mount policies.
- Linux Backend B and verification matrices: added peer-bound IPC and sealed surfaces, role wire codec and Notes persistence, wait-for-touch/keys before compositor start, standalone 1,500-case lock-redaction and PIN proof, plus deterministic fuzz and security matrices covering AMHAL wire/consent (1,056 cases), pkg/net/power (816 cases), notifications/calendar/comms redaction (805 cases), pkg sandbox and app store (235 cases), Linux init planner and supervision (160 cases), DRM/KMS and ALSA PCM, IPC shm, raster/bare-buffer, app-surface v1, Backend B P5 lockout/recovery, and worker epoch isolation.
- Toolchain and repo hygiene: synced `ALIEN_REV` to `f0d7ff81bb6076ae49e8e9f6121f41f5a67da54c`, wired subdirectory suites and orphan-test failure detection into `Makefile`, and removed public review trailers and model names from repo gates and docs.

## 2026-12-28

- Anti-vendor gate (`091326505f`): updated `check_anti_vendor` to compare files cleanly against a single upstream library reference.

## 2026-12-27

- Linux PID 1 init: added the pure boot planner, PID 1 state machine, and system layer of Linux init with bounded failed-kill handling, policy checks, and init verification tests.
- Shared lock fence and isolation: unified the shared lock and authority fence across VirtIO-Sound, audio HAL, power policy, `pkg_sandbox`, `app_store`, `settings`, `net_policy`, `shell`, `window_mgr`, `a11y`, `browser`, `media`, `gestures`, Files, Comms (`os.comms_store` with named recipients), VFS (`os.vfs_cap` with single-entry-per-path and neutral denied views), and Terminal live-grant display; added confirmed teardown wait after missed deadlines and wired the in-process part of Gate P7 isolation.
- Graphics and app surfaces: refactored the software renderer to share directly with the web preview, added scratch-free shape rasterization on reused buffers, and introduced the app-frame message, validator, and clipped drawing path.
- Replay, web preview, and bounds hardening: added native and Wasm32 M1a replay tests, bounded MobileOS replay fixtures and parity checks, in-process P5 boot scenario with pinned capture oracle, `ig_resync_at` web export with wide-integer refusal and held-input cancellation, preview content policy, UTF-8 BOM browser parser hardening, AMHAL little-endian reader and timestamp bounds across IME, gestures, clock/calendar, and AArch64 devices, launcher widget refresh redaction, and `README.md`/`docs/ARCHITECTURE.md` alignment.
- Toolchain: bumped `ALIEN_REV` to `1c7006073d0b`.
