# Terminal, Files, Clock and Calendar, App Store and Settings

MobileOS includes five productivity and system-administration UIs written in pure `--caps none` Alien, each built on
upstream `os.*` libraries and verified against deterministic `360 x 800` RGBA rendering and authority boundaries.

**Status:** Settings with its Display, Privacy, Sound and About sections (`apps/settings.aln`), Clock and
Calendar (`apps/clock_shell.aln` over
`apps/clock.aln` and `apps/clock_cal.aln`), Calculator (`apps/calc.aln`), and Notes (`apps/notes.aln`) run live in
the `hal/web/` preview. `apps/terminal.aln`, `apps/files.aln`, `apps/app_store.aln`, the alarms and timers of
`apps/clock_cal.aln` are standalone host-tested modules not yet connected to the preview shell. Rows the
preview host cannot honor, such as brightness and volume, say so in Settings instead of pretending to apply.
Gate P7 has an in-process isolation harness in
`tests/workers/test_p7_isolation_harness.aln` (see docs/ARCHITECTURE.md Section 8.1); live hostile-app process
isolation on device or emulator is still open, and current sandbox checks enforce in-process policy only.

<p>
  <img alt="AlienMobile OS Terminal, Files, Clock and Calendar, App Store and Settings showcase" src="assets/mobileos-productivity-system.gif" width="380">
</p>

## VT100 Terminal (`apps/terminal.aln`)

- **Upstream Terminal Emulation:** Delegates ANSI/VT100 escape-sequence parsing and cell grid management to upstream
  `os.vt100` while keeping `TerminalState`'s constructor private so callers cannot forge authority grants or session
  epochs.
- **Sandboxed Command Shell:** Renders a 44 x 32 color terminal grid with 256-line scrollback ring, command history,
  and built-in inspection commands (`help`, `uname`, `status`, `grants`, `uptime`, `echo`, `history`, `clear`).

## Capability-Scoped Files Manager (`apps/files.aln`, `core/vfs.aln`)

- **Root-Scoped VFS Capabilities:** Every directory listing, file creation, deletion, and read is authorized by a
  `VfsCap` minted for the app's root prefix (such as `/apps/files`) with byte and entry quotas (`QUOTA 1389/8192 B`),
  path normalization from `os.vfs`, and SHA-256 tree digests.
- **Built-in Text and Hex Previewers:** Opens sanitized text previews and includes a one-tap `[HEX PREVIEW]` mode for
  inspecting raw bytes alongside ASCII columns. Denied or locked views remain neutral under `lock-fenced?`.

## Clock, Alarms, Stopwatch and Calendar (`apps/clock_cal.aln`, `core/calendar_math.aln`)

- **Four-Tab Timekeeping Suite:** Combines Clock/Alarms (with snooze, dismiss, and lock-screen ring banners), countdown
  Timers, monotonic Stopwatch with laps, and a full Gregorian Calendar month grid (`os.calendar`).
- **Agenda and Conflict Highlighting:** Highlights the selected date, displays day dots across the month grid, and
  lists scheduled events with overlap/conflict markers (`[CONF]`).
- **Live in the Preview Shell:** `apps/clock_shell.aln` puts the Clock half (trusted local time and date plus the
  stopwatch) and a Calendar half (month grid, previous, today and next, day selection, and the selected day's
  agenda) inside the shell's own layout, paging, lock, consent and shade rules. The host reports wall clock
  readings with the UTC offset that applies at that moment, so daylight saving needs no time zone table. Until a
  host reports one, and again after an invalid or jumped reading, every clock in the shell says so instead of
  showing a demo time; a jump re-anchors only when the next reading confirms it. Untrusted wire and UI clock
  ticks move nothing but their sequence number, while the trusted host tick carries its own receipt to the wall
  clock, stopwatch and animation. The calendar opens on the trusted date of the first surface that actually
  carries one, so a fault screen, a covered view or a page holding only its agenda or switch does not record a
  date nobody saw. Later visits keep the day that was showing. The shell has no
  event store or editor yet, so its agenda honestly says `NO EVENTS` rather than seeding samples, and alarms and
  timers stay in the standalone module until the shell can set one.

## Signed Sandbox App Store (`apps/app_store.aln`, `core/pkg_sandbox.aln`)

- **Cryptographic Package Verification:** Uses upstream `os.pkg_sandbox`, `os.pkg_install`, and `os.boot_codec` to
  verify Ed25519 signatures against the registry's trusted keyring (the standalone fixture uses a demo-only key
  `alienos-root-2026`, never a production device root) before installing or upgrading any app.
- **Zero-Ambient Capability Installation:** Catalog cards display requested capabilities (`STOR`, `NET`, `LOC`, `CAM`,
  `MIC`) up front, install packages with zero granted capabilities (rendered as `SANDBOX: ACTIVE ISOLATED` for
  in-process policy enforcement; OS-level P7 hostile-app isolation is future work), and expose per-cap revocation and
  P4 consent-intent bindings under the `INSTALLED` tab.

## Tabbed System Settings (`apps/settings.aln`, `core/notifications.aln`, `core/power_thermal.aln`)

- **Four System Sections:** Organizes Display (theme, dark mode, density, brightness slider, touch indicator), Privacy
  (active capability grants, lock-screen sensitive redaction, replay recording state), Sound (volume, mute, wireless
  toggles), and About (backend kind W/B/A, OS build, authority summary).
- **Quick Settings Synchronization:** Shares toggle state with `core/notifications.aln` (`os.notifications`) and honors
  `settings-sync-authority` so locked or modal-occluded screens reject unintended taps.

## Related Tests and Modules

- Source: [apps/terminal.aln](../apps/terminal.aln), [apps/files.aln](../apps/files.aln),
  [core/vfs.aln](../core/vfs.aln), [apps/clock_cal.aln](../apps/clock_cal.aln),
  [core/calendar_math.aln](../core/calendar_math.aln), [apps/app_store.aln](../apps/app_store.aln),
  [core/pkg_sandbox.aln](../core/pkg_sandbox.aln), [apps/settings.aln](../apps/settings.aln)
- Tests: [tests/test_terminal.aln](../tests/test_terminal.aln),
  [tests/test_files_app.aln](../tests/test_files_app.aln),
  [tests/test_files_vfs.aln](../tests/test_files_vfs.aln),
  [tests/test_clock_cal.aln](../tests/test_clock_cal.aln),
  [tests/ui/test_clock_shell.aln](../tests/ui/test_clock_shell.aln),
  [tests/test_app_store.aln](../tests/test_app_store.aln),
  [tests/test_pkg_sandbox.aln](../tests/test_pkg_sandbox.aln),
  [tests/test_settings_app.aln](../tests/test_settings_app.aln),
  [tests/test_settings_notifications.aln](../tests/test_settings_notifications.aln)
