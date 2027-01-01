# AlienMobile OS Architecture

Status: **Milestone 1a foundation preview**, in progress. These parts run together in the Backend W Wasm32 browser
preview: the AMHAL-1 codec (version 1 of the message protocol between userspace and its host backend), the authority
and consent module, the 32-bit RGBA software compositor, and a shell with a lock screen, a launcher, permission
prompts, an on-screen keyboard in Notes, and four apps (Clock and Calendar, Calculator, Notes, and Settings
with its four sections).
`core/` and `apps/` are pure Alien (`--caps none`, no host capabilities).

Other modules have their own tests but are not connected to the preview: the notification
center, the alarms and timers of the standalone Clock and Calendar module, Mobile AlienBrowser, Terminal, media,
Files, communications, launcher and window manager, App Store, gestures, keychain, attestation policy, and power and network policy. The Linux and AArch64 HAL adapters are
tested on a host with simulated devices. Section 2.1 lists what comes from upstream, and Section 8 gives the gate
status.

The sections below describe the target architecture and note current implementation where it differs. **Measured**
facts were observed on a running system. **Unproven** plans need a named gate to pass before anyone may claim them.

## 1. Goal

One pure-Alien phone userspace (compositor, lock screen, launcher, permission prompts, apps) that runs unchanged on
three hosts:

- **Backend A, bare metal:** the AlienOS `unified_a64` microkernel, no Linux. First target: QEMU AArch64 `virt`.
- **Backend B, real phones:** a Linux kernel for drivers, scheduling, memory protection and process isolation, with
  our userspace as PID 1. No Android userspace.
- **Backend W, browser preview:** the same userspace compiled to Wasm32, zero server.

### 1.1 Non-goals for Milestone 1

- Cellular calls, SMS, camera capture, GPU acceleration, and suspend/resume. The protocol reserves room for them.
- Third-party app installation. Milestone 1 apps are bundled.
- A security claim for Backend B against a hostile Linux kernel, device firmware or DMA-capable peripheral.
- Android app compatibility, at any milestone.

## 2. Starting point: what upstream provides

Upstream is [`alienlang/alien`](https://github.com/alienlang/alien). This repo consumes it directly via
`--lib-dir "$ALIEN_HOME/lib"` at the commit in `ALIEN_REV`, so upstream improvements arrive with each reviewed
`ALIEN_REV` bump. The rule is to never copy, vendor, fork or reimplement upstream libraries (`lib/browser/*`,
`lib/os/*`, `lib/media_*.aln`, `lib/db_mobile/*`, `lib/ml_mobile/*`, `lib/touch/*`, and stdlib modules such as `html5`,
`doc.markdown` and `crypto*`). Section 2.1 lists the older modules that are still local.
`tools/scripts/check_anti_vendor.aln`, part of the hygiene gate, refuses upstream module names, reserved paths and
copied file headers.

Any general OS capability that is not mobile-specific MUST live in `alienlang/alien` under `lib/os/` (using nested
subdirectories as needed to comply with the `<= 50` files-per-dir rule) as a UI-free headless library so AlienOS Desktop
and other form factors reuse it without duplicating code. `alienlang/mobileos` holds only mobile-specific UI/UX views
(`apps/*.aln`), mobile shell/touch composition, and mobile HAL bindings.

### 2.1 What this repository imports today

Most general modules in `core/` are adapters. Each one imports an upstream library and keeps the parts listed here:

- **`core/a11y.aln`** uses `os.a11y`. Local: the prompt layout and the translation from authority state.
- **`core/app_broker.aln`** reads the ledger state of a consent prompt through `os.consent_state`. The module is
  mobile-specific and builds on `core/amhal.aln`, `core/app_surface.aln`, `core/authority.aln` and `core/pkg_sandbox.aln`.
- **`core/attestation_nonce_policy.aln`** uses the app id and signer id rules and the package limit of `os.pkg_sandbox`.
  Local: who may attest the phone, what the signed bytes say, how long a challenge is good, and what two apps or two
  services could link. An app needs a live `CAP-ATTEST` grant of `core/authority.aln`: the foreground is not a grant.
  It stays in `mobileos/core/` because its rules are those of this phone: it asks `auth/lock-fenced?`, the foreground
  app and the grant ledger of `core/authority.aln`, it splits its tables by our `app.*`, `sys.*` and package ids, and it
  takes its time from `CLOCK_BOOTTIME` through `hal/linux/clock_base.aln`. It makes no key and signs nothing. The
  keystore, the certificate chain and the signature belong in upstream `lib/os/`. Nothing calls it yet. The header of the
  file lists what the broker host must do, names the trusted source of every input and says what a verifier must check.
- **`core/authority.aln`** uses `os.consent_state` and `os.ui_access`. Local: see Section 4.2.
- **`core/bg_job_scheduler.aln`** uses `os.bg_job_engine`. Local: MobileOS admissibility (the `auth/lock-fenced?`, doze, low-power and thermal bans and the per-job network rules), the monotonic authority fences, and the per-job `needs-network` / `allow-metered` constraint table pruned on cancel and dead letter. Queue, capacity, quota, charging, retry, timeout and teardown stay upstream. Queue transfer across PIN identities isn't supported, so the host tears down and reinitializes the scheduler at identity handoff rather than expecting system jobs to survive a refused transfer. The pinned engine has no selective run cancellation that requeues, so a fence cancellation drops a genuinely running job on teardown and the host, which owns the original description, has to reschedule it with its retry counter reset. A tick reports only starts and gives no cancellation count, so the host reconciles run transitions itself or uses environment sync when it needs that count. Skipped genuine authority transitions are accepted, because the scheduler can miss a snapshot; an earlier acknowledgement replayed after quarantine can equal an unobserved genuine teardown and restart, so the host supplies the newest authority rather than replaying it. Session moves only with focus and sequence in this lineage, which means the suite can't isolate the session check and doesn't claim to.
- **`core/calendar_math.aln`** uses `os.calendar`. Local: alarm, tick and serialization behaviour that differs upstream,
  and some small operations kept for speed.
- **`core/comms_store.aln`** uses `os.comms_store` for the contact, message, thread and preview record types, limits,
  capability bits, error codes, text and handle checks, contact reads and search, and setting the lock and prompt flags.
  Local: message encryption, MACs, nonces, keys and key rotation, and every operation that runs them; contact changes;
  the lock and prompt checks and the authority sync; previews, canons and hashes; the reply that checks its recipient;
  and a store type of its own, so `os.comms_store` functions do not accept a MobileOS store.
- **`core/gestures.aln`** uses `os.gestures`. Local: the mobile edge policy, cancelling touches while the phone is
  locked or a prompt is open, and the state hash.
- **`core/ime.aln`** uses `os.ime`. Local: AMHAL-1 touch input, the state hash, keyboard drawing, and the
  SHIFT-after-SPACE rule (SPACE leaves SHIFT active; a character key releases it).
- **`core/keychain.aln`** uses `os.keychain`. Local: the `AuthorityState` to `KcAuthPolicy` binding (pin salt and digest
  as two values, `SVC-STORE` quarantine and revocation barrier, live-grant focus and session epoch checks, and one-shot
  consumption in `AuthorityState` only). All KDF, AEAD, quotas, version floors, lockout and wiping come from upstream.
  Stored vault bytes did not change, but live sessions end at the switch and audit hashes changed (the upstream hash
  commits fields the old module did not have). A caller of `keychain-export-app` must keep the returned vault state
  and the returned authority state, not the inputs; keeping an old `AuthorityState` snapshot can repeat a one-shot
  export, as before. The policy's boot epoch is only a compatibility value copied from the vault on every call, so
  the adapter does not invalidate a kept pre-boot authority value or its grants. Discarding or reinitializing that
  state across a boot needs a trusted boot step, and no production step connects this module to a vault yet. For a
  usable identity, the locked field carries the shared `auth/lock-fenced?` rule, so vault work stays refused between PIN acceptance and
  the neutral frame.
- **`core/net_policy.aln`** uses `os.net_policy`. Local: the bindings to authority and power state, the state hash and
  the replay fences.
- **`core/notifications.aln`** uses `os.notifications`. Local: authority fencing, shade layout, drawing and summaries.
- **`core/pkg_sandbox.aln`** uses `os.pkg_sandbox`, `os.pkg_install` and `os.boot_codec`. Local: private registry and
  handle types, the binding to authority state, the signature checks before each signed install or publisher rotation,
  the reserved `sys` and `sys.*` ids, refusal codes, refusal order and messages, and the 56-bit state hash.
- **`core/power_thermal.aln`** uses `os.power_thermal`. Local: lock sync with the authority, the state hash and one
  stricter telemetry rule.
- **`core/raster.aln`** uses `os.raster_2d` and the glyphs in `os.ui_font`. Local: the replay mask color binding,
  text and stroke rules, and DisplayList execution.
- **`core/shell.aln`** reads display lock state through `os.consent_state`.
- **`core/tls_pin_policy.aln`** uses `os.net_url` for host names and `os.pkg_sandbox` for app ids and digest syntax.
  Local, because each part is bound to this phone: the key (SPKI) pins and HSTS preloads of the MobileOS update and
  store hosts, which are build data; pins and HSTS that are separate for each `app.*` or installed app, with at most 4
  pins and 62 HSTS entries each, no HSTS limit that apps share and no view of another app's entries; the floor for TLS
  connections of apps and services; and the `http://` decision, which comes on top of `core/net_policy.aln`, because
  that module does not look at the scheme. A host whose HSTS entry does not fit never gets `http://` while the entry
  would be in force. The update and store hosts refuse every connection once their build pins have expired, so new pins
  must ship well before.
  The module parses no certificate and runs no handshake. Such general X.509, TLS, OCSP and fingerprint code belongs
  upstream in `alienlang/alien`. Nothing calls the module yet: connecting it to the TLS stack and the app broker is
  pending.
- **`core/vfs.aln`** uses the path rules in `os.vfs` (canonical form, containment, join, immutable prefixes). Local: the
  file tree, capabilities, quotas and tighter path limits.
- **`core/window_mgr.aln`** uses `os.widget_host`. Local: the authority adapter and the MobileOS state hash.
- **`hal/linux/init_linux.aln`** uses `os.init` for the PID 1 supervisor.
- **`hal/linux/pkg_mount_policy.aln`** uses `core/pkg_sandbox.aln` for the installed generation of a package and for the
  rules for package ids. Local: which image may be mounted, which mount may start workers, and when it goes away.
- **`apps/files.aln`** uses `os.notifications` to sanitize text in its standalone surface.
- **`apps/media.aln`** uses `os.media`, `os.media_ops`, `os.media_session`, `os.media_sm` and `os.access` for the camera
  and its privacy indicator, plus `image` and `png_decode`.
- **`apps/terminal.aln`** uses `os.vt100` for the parser, screen, scrollback, line editor and history.
- **`apps/browser.aln`** uses `browser.sec_url`, `browser.verify_sec`, `browser.web_v18_bidi`, `browser.web_v18_rrect`,
  `html5`, `doc.markdown`, `doc.markdown_lines` and `doc.markdown_text`. It does not use the upstream painter.

These `core/` modules import no `os.*` library:

- `core/amhal.aln` is mobile-specific. `core/app_surface.aln` and `core/replay.aln` build on it and `core/raster.aln`.
- `core/settings_schema_policy.aln` holds the schema and write rules for a closed 13-key brokered subset of the settings,
  for a future settings broker that is not implemented yet.

General modules that are still local are tracked for upstream migration. They are not precedent for adding new general
OS libraries here.

Planned, not imported yet:

- **`lib/touch/`** (UI tree, layout, animation). `touch.desktop_host` redraws the whole tree into a new full-frame
  buffer on each call, so it serves as a reference image only. Needs: a damage-clipped renderer.
- **The `lib/browser/` painter and glyph atlas**, **`lib/db_mobile/`** and **`lib/audio_rt/`**.
- **The AlienOS microkernel** in `examples/alien_os/unified_a64/`, with hybrid post-quantum verified boot.

Still needed in `lib/os/`: framebuffer height above the current 2160 limit in `os.display_paint`, and network and
location capability kinds with "while in use" grants in `os.consent_state`.

### 2.2 Measured facts that shape the design

The following historical observations are from the upstream kernel at `0f79e4c9abd` under `qemu-system-aarch64`
11.1.1 (TCG, `virt-8.2`, GICv3).

- **The kernel booted live, then stalled.** It passed verified boot, entered EL0, and `init` spawned three more signed
  services. They never ran. A 12 s trace showed roughly 3,700 to 4,500 `SVC` entries, all from `init`, and no EL1 fault.
- **Cause of the stall.** The kernel gave each service its own CPU and spun in place on a blocking receive. The
  design needed four CPUs, and there was no code to start CPUs 1 to 3. The kernel saved no register state per domain,
  so one CPU could not switch between domains.
- **The documented launcher did not work.** QEMU assigned `-device` entries from the top MMIO slot down, while the
  kernel expected slots 0, 1 and 2. The documented boot-info address was `0x40006200` and the kernel read `0x43fff000`.
- **The `unified_a64` suite had no live boot test.** It accepted `--require-a64-qemu` and only checked for tools.
- **No console.** The kernel had no UART driver, so a failed boot was silent.
- **Domains were tiny.** A domain had a 2 MiB address window, 268 KiB of pool RAM and a 256 KiB program limit. There
  were four pool slots and four fixed service ids. IPC moved one 4 KiB page per message. Floating point and SIMD
  trapped.
- **Bare-metal target support was limited to Typed Alien-S.** `--target aarch64-none` accepted only Typed Alien-S.
- **The runtime needed few system calls and a large address space.** One allocation-heavy `aarch64-linux` program used
  eight kinds of call and reserved two 1 GiB regions with lazy commit. Other programs also called `getrandom` at start.
  The runtime read `RLIMIT_AS` and adapted to a program-dependent limit.

At the pinned `ALIEN_REV` some of this has changed. The upstream kernel logs to a UART and has code to start CPUs 1 to
3, and its documentation gives the boot-info address as `0x43fff000`. Its test suite has QEMU tests that check UART
markers for SMP boot with all four services, and for VirtIO-GPU, VirtIO-Input and VirtIO-Sound. They report SKIP when
QEMU or the boot artifacts are missing. A domain still keeps its own CPU while it waits. These tests cover the upstream
kernel and its signed services. MobileOS CI does not run them, and MobileOS boot evidence is tracked under P6.

Garbage-collected Alien on bare metal remains unproven (K5): `--target aarch64-none` still accepts only Typed Alien-S.

## 3. Structure

### 3.1 Layers

- **Apps:** pure `.aln` reducers plus a view function. No ambient authority.
- **Mobile core:** pure `.aln`, `--caps none`. Session and lock state, launcher, gestures, status strip,
  notifications, prompts, keyboard, app lifecycle.
- **Compositor:** pure `.aln`. Takes validated display lists, produces damaged pixel rectangles.
- **HAL port (AMHAL-1):** the only boundary between userspace and a backend.
- **Backend:** Typed Alien-S and thin `.aln` adapters. The only code that differs between hosts.

There is no Typed Alien-S file in this repository yet. The adapters in `hal/` are `.aln`, plus the preview page.

### 3.2 The pure core and replay

    step   : State * Event -> State * (list Effect)
    render : State -> DisplayList

- `Event` covers touch, key, text, clock tick, mode change, HAL reply, app message and app exit.
- The core never reads a clock, random source or device. All of these arrive as events.
- **Replay fixture:** a versioned file with canonical little-endian initial state, assets, fonts, display mode and
  scale, and a totally ordered event list. Asynchronous replies are recorded in delivery order. Touch coordinates use
  1/256 density-independent fixed-point pixels with round-half-even.
- **Claim:** the same fixture gives the same canonical state and the same 32-bit RGBA software-rendered pixels on every
  architecture. The hash covers the compositor output, before the host presents it.
- **Limit of the claim:** surfaces fed by pixel buffers (video, camera, canvas) are masked to a fixed constant
  (`0xFF202020`), because their content is not in the log. Rendering uses integer or fixed-point math so results do not
  depend on the host. Finite fixture parity is regression evidence, not a formal proof over all inputs.
- Recording is off by default. Raw and derived PIN and secure-field events are never recorded.
- Replay checks determinism. It is not evidence that a real user approved anything.

In `core/shell.aln` these are `shell-step`, which returns the new state and a list of `ShellCmd`, and
`shell-display-list`. The current tests build replay traces in code and compare state and pre-presentation RGBA hashes.
The versioned fixture file is part of the design.

### 3.3 AMHAL-1

AMHAL-1 is a message protocol, not a set of function calls, so the transport can change without touching userspace:
in-process on W, Unix sockets with shared memory on B, kernel IPC on A.

**Framing**

- A session starts with `hello(version, features)`. Unknown features are off. Unknown opcodes return an error.
- Headers are fixed-size little-endian: port, opcode, sequence number, payload length, session generation and object
  generation.
- The peer's identity comes from the transport, never from the message. Both requests and object handles carry
  session and object generations; any request or handle with an old generation is rejected.
- Payloads and queues have per-opcode bounds. A full queue refuses the sender instead of growing.
- Decoders are total. Recoverable decode errors return an error with no state change and keep the channel open. Fatal
  channel errors (framing violations, forged handle ownership, or repeated overflow) close the channel and trigger
  teardown.

**Buffers**

- Every buffer belongs to one pool, and every pool to one app and generation. Pools are never shared or recycled
  between apps, and freed memory is zeroed.
- On peer exit or fatal channel error, the backend closes the channel, stops or replaces any active or queued scanout
  referencing that peer's buffers independently of the peer, waits for `released`, then zeros and frees the pool. If
  fencing fails or times out, the memory is quarantined and never reused.
- Wire opcodes will align with upstream `os.hal_core` and `os.display` before M1a freezes AMHAL-1.
- The receiver validates only bytes the sender can no longer change:
  - On A, page moves remove the sender's mapping, and K3 multi-page shared objects revoke the sender's mapping before
    validation.
  - On B, passing a file descriptor does not. The compositor therefore copies display lists before validating them,
    and copies pixel buffers on commit (or requires `F_SEAL_WRITE` on a fresh unmapped file). Shared files are sealed
    against resizing (`F_SEAL_SHRINK | F_SEAL_GROW`) before they are mapped, since a shrunk file would crash the reader.

**`display` port**

- Requests: `get-mode`, `alloc-buffer`, `present(buffer, damage, mode-epoch, content-digest)`.
- Events: `presented(seq, time, present-gen, content-digest, event-seq)`, `released(buffer)`, and
  `mode-changed(size, scale, rotation, safe-insets, mode-epoch, event-seq)`. Presented and released are separate
  events.
- `content-digest` is optional on frames with no prompt; when a prompt is shown, it covers the prompt's own display list
  and geometry. `present-gen` advances only when the prompt or anything covering it changes, so a status-strip clock
  tick does not cancel an open prompt.
- The trusted display backend repeats `content-digest` in `presented` only once that complete frame is on scanout,
  stamping `event-seq` from one shared trusted ordering stream covering display, focus, mode, touch, key and system
  accessibility events. Each trusted producer assigns `event-seq` at its effective transition point so earlier
  transitions cannot enter the stream out of order.
- The compositor keeps one canonical back buffer and copies damage into scanout buffers. Each scanout buffer records
  the last frame it holds, and receives all damage since then. A stale buffer is never shown.

**`input` port**

- Touch frames carry `event-seq` from the shared trusted stream, contact id, position, phase and time, plus optional
  contact size, pressure and tool type.
- Key events carry `event-seq` and a key code. Text arrives through the keyboard (Section 3.6), not as key codes.
- Every frame carries the mode epoch. Mode changes and resume advance the epoch together for display and input; input
  from an old epoch cancels its gesture instead of being re-mapped.
- Lost or dropped input cancels every active contact.

**`clock` port**

- One monotonic clock times `input`, `display` and `clock`. A second clock that includes suspend is reserved.

**`power` port**

- Events: `memory-pressure(level)`. Reserved: `suspend`, `resume`.

The `store`, `net` and `audio` ports are named here and specified before the stage that first uses them. `radio`,
`camera` and `sensor` are reserved names only. None of these six has a port number in the code yet.

**Current codec**

- `core/amhal.aln` implements the 20-byte header, a payload bound for each opcode, and payload codecs for touch, key,
  clock tick, mode change, presented, heartbeat, lock and revocation acknowledgement. Its other opcodes, including
  `hello`, have only a number and a bound.
- The assigned ports are `control`, `display`, `input`, `clock`, `power`, `a11y` and `authority`.
- The mode-change payload carries size, mode epoch, time and `event-seq`, but not scale, rotation or insets. The touch
  payload has no contact size, pressure or tool type.

### 3.4 Rendering

- Apps submit display lists, not pixels. The compositor validates and rasterizes them.
- **Cost limits:** each app has a per-frame budget for operations, pixels touched and effects. Past the budget, the
  compositor keeps the app's last good frame. System surfaces are drawn first, so an app cannot stall the lock screen
  or a prompt.
- Rendering starts in software. A 1080 x 2400 frame is about 10 MB, so full redraws at 60 Hz write about 620 MB/s
  before overdraw and scanout copies.
- **Unproven:** smooth software scrolling at 1080 x 2400. We make no 60 Hz claim until gate P1 passes. If it fails, the
  options are a lower internal resolution, hardware planes for scrolling, or a GPU backend behind `display`.
- The reference preview is 360 x 800 at scale 1. Layout uses density-independent units.

Backend W draws the shell's display list through `core/raster.aln` in short strips and copies them into a reusable
RGBA buffer. The Linux and AArch64 adapters copy damaged rectangles, in host tests only. Standalone apps draw into
an RGBA buffer through `core/raster.aln`, which also paints the replay mask. Per-app display lists and frame budgets
are planned.

### 3.5 Process model

- System roles: `init`, `compositor` (with mobile core and input routing), `authority`, `store`, `net`, `audio`.
- Each app instance is its own process: an EL0 domain on A, a sandboxed process on B, a Wasm instance on W.
- **Compositor and mobile core share a process**, because the prompt, the pixels under a tap and the input routing
  must agree. That process is trusted for consent and PIN entry on every backend, and stores no long-term secrets. It
  has no parsers for images, app fonts, or media. Keeping `authority` separate protects stored keys, the PIN verifier,
  retry counters and the capability ledger.
- **App channels:** an app has one channel to the compositor and one to each service it holds a grant for. The
  `authority` role creates service channels. Apps never receive a raw device, network, or service-owned file descriptor.
- An app crash returns to the launcher. A compositor crash restarts it in the locked state.

`core/app_lifecycle_reaper.aln` is the pure policy for at most six isolated app workers (the reaper caps its
table at six; `core/authority.aln` admits more built-in ids overall). Each worker keeps a launch generation, a
host pid, a launch transport and a separate teardown token across exit, crash, reap and restart reconciliation.
The restart fence blocks new launches and foreground promotions until the restored teardowns are acknowledged.
Over-cap page charges stay counted until the ack lands, worker receipts bind to their worker transport, supervisor
receipts bind to a trusted supervisor transport distinct from every worker endpoint, live authority epochs never
regress except that supervisor receipts drain and re-anchor while locked or fenced after an authority reinit, and
prompt protection follows the effective prompt. A quarantined service does not count as a device lock fence.
Restart restores every persisted record, including REAPED rows. Nothing calls it yet.

Backend W runs its bundled apps as reducers in the shell's Wasm instance. The per-app process model above is planned.

`core/app_broker.aln` is the host-side policy for it, tested on its own and not used by the shell yet. Its rules:

- **Launches:** it decides which app may run and numbers every launch. The host ties the endpoint of a launch to the
  channel of its one worker. The next launch of the app waits until the host confirms that this endpoint is closed.
- **Messages:** a message counts only from the endpoint of the running launch. It is refused when it names another
  launch or an older mode epoch or focus epoch, repeats a sequence number, comes from the background, or arrives while
  the shared lock rule of Section 4.1 holds. Only the answer to the watchdog may come from the background, in any focus
  epoch.
- **End of a launch:** a missed deadline, a crash, a fatal frame or repeated bad messages quarantine the app. An app
  that missed its deadline is ended before its next message is looked at. An update, a removal or a revoked signer ends
  the launch of the package, also when the registry is at its last epoch and no counter moves. In all cases its request
  and grants end too.
- **Watchdogs:** a lock, a mode change or a revocation fence clears every deadline in the call that starts or first sees
  it. An app that is already overdue by the latest trusted time is quarantined instead, also when it exits, its endpoint
  closes or its package changes. Locks, mode changes and focus changes carry the trusted receipt time, apart from the
  stamp of the event, and are never refused for it. The broker remembers that time, also from a refused call, and every
  teardown runs by the latest one, also the cooldown of a consent prompt that it closes.
- **Drawing:** the host asks right before it draws a frame, with the fresh trusted time of that moment. The answer is no
  when the app is overdue by then, or when that time is before the latest trusted one.
- **Packages:** the packages of the running launches are looked at again when a counter of the registry moved, on every
  call at its last consent epoch and on every package report. Every message also checks the package and signers of its
  own launch, as launch, focus and drawing do. A signer that was seen revoked stays revoked: a registry that shows it as
  active is older, also when its counters are the same. An older registry is refused before anything in it is
  remembered. A report says whether it was taken, and whether the cleanup in the authority still has to happen.
- **Capabilities:** a request that the broker finds valid goes to `core/authority.aln`, which admits all six
  built-in isolated apps to focus and consent. The broker can only refuse more. A decision counts only in the
  current authority state and with the current package registry. Older copies of either are refused when a counter,
  a denied or cancelled prompt or a revocation that was seen gives them away. A grant that was seen gone stays gone.
- **Settling a request:** settling takes the receipt time too. The launch that asked is checked at that time: an overdue
  one is quarantined and gets no grant, and a time before the latest trusted one is refused while the request waits.
  With no request waiting, only the time is remembered.
- **Owed teardown:** when a launch ends while only an older authority state is at hand, the next call with the current
  one takes the app out of the front, whether or not it accepts what was asked. This admits nothing by itself: a broker
  that had yet to follow a change of the authority still has to be synced.
- **Lock:** services named in a second lock are added to the ones that still have to confirm. A lock that comes with an
  older authority state fences the broker until the current state is locked with the same services.

Before the shell uses it, one owner must serialize the App Store and authority-backed capability revocation with the
broker: installs, updates, removals, and key and capability revocations run in the same queue as the broker calls, and a
registry change is reported to the broker before anything else. `pkg-revoke-cap` changes only the registry, so the same
step must revoke in `core/authority.aln` and call `broker-sync`.

Starting, stopping and confining the workers is left to the host adapters, and none does it yet.

`core/worker_input_router.aln` is the pure, standalone input plus IME routing and replay-redaction policy
connecting `core/authority.aln` and `core/app_broker.aln`, ready for shell wiring. Its
system-first precedence is, highest first: hard fences (revocation wait, display quarantine,
incomplete lock or neutral latch frames, PIN retry lockout); the active PIN keypad, which sits
above the plain lock screen because it is the unlock surface and below every hard fence; the
active trusted consent prompt; system chrome and the system IME surface; and only then the
focused live worker app, with coordinates translated to app-local viewport space. Lock and
revocation state is enforced before any clock check, a rolled-back authority
state is refused without mutating router state, and PIN keypad events never enter replay logs.

### 3.6 Text input

- The keyboard is a system surface. Milestone 1 has no third-party keyboards.
- The focused app opens a text session. The keyboard sends commit, composition, delete and selection events to that
  session only. Losing focus ends the session.
- The keyboard reports its height, and the app view shrinks to fit.
- PIN entry uses a separate system keypad owned by the compositor. While it is active, raw touch coordinates and
  derived keypad events are routed only to the keypad handler, never delivered to any app, and never written to replay
  logs. Completed PIN candidate submissions are sent to `authority`, which alone verifies the PIN, charges the retry
  counter and returns an unlock result. Routing keypad input directly to `authority` is a later hardening option.

The on-screen keyboard in `core/ime.aln` takes its layout, key handling and text sessions from upstream `os.ime`. The
preview shell uses it for Notes, alongside the separate PIN keypad and browser key events. Connecting it to text input
in other apps is pending.

`core/worker_input_router.aln` routes that input: a fresh consent prompt ignores taps until its settle delay
passes on trusted time, only the focused unfenced live app may open a text session, IME events go to that
session and no other, and losing focus, locking, PIN or prompt activation, launch end or quarantine ends
the session at once. Password and OTP fields suppress replay-log writes and IME learning.

### 3.7 Accessibility

- Every view carries a semantic tree (role, label, actions) beside its display list, as upstream `browser.a11y` does.
- For a prompt, an authenticated system-owned accessibility service may submit
  `accessible-activate(request-id, button-id, present-gen, content-digest, action-time, event-seq)` in the same
  trusted ordering domain, under the same exposure dwell, watermark, generation/digest binding, cancellation and
  single-use rules as a touch tap. Apps can never issue it.
- Milestone 1 calls for the tree and tests of accessible activation from the system harness. A full screen reader
  comes later.

`core/a11y.aln` adapts the semantic tree in upstream `os.a11y`. `shell-a11y-tree` in `core/shell.aln` describes every
preview view, and drawing and touch use the same layout. Tests cover the tree, trusted accessible activation and
native-vs-Wasm32 parity. Exposing the tree to assistive technology on the preview page is pending.

## 4. Capabilities and prompts

### 4.1 Authority

- An app starts with a surface, its input and a private storage space. Everything else is a capability.
- `authority` owns the capability table. A capability names an object, rights, the app instance and an epoch.
- Services enforce it. Each service serializes live-epoch validation with effect commit so a concurrent revoke cannot
  race past the check.
- **Revocation** is complete only after each affected service has cancelled queued work, closed live streams,
  unmapped or closed active shared handles, and acknowledged within a fixed deadline. A service that misses the
  deadline is killed, quarantined and disconnected before revocation finishes. Data already delivered to an app cannot
  be recalled, and the UI must not suggest otherwise.
- **Lifecycle session fence:** on screen lock, the compositor immediately covers app content, shows the lock screen and
  stops app input without waiting. Screen unlock, focus-loss grant completion (for `once` and `while in use` grants),
  and compositor restart do not issue or honor grants until `authority` finishes this revocation barrier across every
  affected service. If `authority` fails to respond within its deadline, the system stays locked while `init` restarts
  `authority` (dropping all grants).
- **Decision epoch binding:** every pending prompt decision is bound to the app instance and its current focus and
  session epoch. `authority` rechecks that epoch and consumes the decision atomically at grant issuance, serialized
  with epoch transitions, so a delayed decision arriving after focus loss and regain or lock and unlock is rejected.
- **Grant lifetimes:**
  - `once` covers one single operation or one foreground stream, and ends on screen lock, focus loss, app exit or
    `authority` restart.
  - `while in use` ends when the app leaves the foreground, the screen locks, the app exits, or `authority` restarts.
  - Services drop all live grants and streams when `authority` restarts. There is no silent permanent grant.

**Shared lock rule.** `core/authority.aln` exports one rule for "the device counts as locked", `lock-fenced?`
(`auth/lock-fenced?` in callers). It is true while any of these holds:

- the authority is locked;
- a revocation is still waiting for a service;
- the display lock state is anything but unlocked. After an accepted PIN, this lasts until the display confirms the
  matching neutral frame;
- the display is quarantined, which means any display state except running, so a pending quarantine and a recovery count
  too.

While the rule is true, a caller must refuse everything that needs an unlocked device and show its locked view. New
callers should ask the rule, not the single fields. The authority itself uses it to refuse new prompts, prompt
decisions, grant checks and single-use grants. Outside the authority, many core and app modules call it,
including `core/keychain.aln` and `apps/clock_cal.aln`. A
quarantined service is not part of the rule. That is checked separately, for the capability the service enforces. The
comment on the function gives the exact scope.

**Which apps may ask.** `auth-valid-focus-app?` in `core/authority.aln` lists the built-in ids that may take focus and
ask for consent, among them the six isolated worker apps: `app.terminal`, `app.browser`, `app.settings`, `app.files`,
`app.comms` and `app.store`. Every other `app.` or `sys.` id is refused, and a third-party id needs at least three
labels. The list is not scoped by capability: every admitted app may ask for any valid kind, and the user decides each
request. All of them are under the same lock, focus, dwell, digest, single-use, revocation and quarantine rules.

Terminal shows its grants from a snapshot of this ledger, and the shell that wires Terminal in owes that snapshot a
contract. `core/authority.aln` admits `app.terminal` to focus and consent like the other built-in apps, so a real sync
shows the grants the user allowed that are still live, and none before that. The shell has no Terminal view yet and
refuses consent requests for it.

- **Refresh before showing or accepting anything.** The shell calls `terminal-sync-authority` before it presents
  Terminal, before it routes a key or touch to Terminal, and again after every authority transition that could change
  the answer, such as a lock, an unlock, a focus change, a grant, a consumption, a revocation, a quarantine or a
  restart. Every call passes only the current `AuthorityState` value, never a kept copy, because the sync can't tell
  the two apart and an older snapshot would restore the older epoch and grants over a newer one. The first sync binds
  the state, so only a later sync can change its epoch or grants, while uptime arrives through `terminal-on-tick`.
- **One lock rule for pixels and input.** Presentation and input both ask `auth/lock-fenced?`, never a single field
  such as `locked`. While it holds, the shell covers Terminal and stops its input without waiting, which matters most
  in the states where no single field says locked, such as an accepted PIN whose neutral frame hasn't arrived yet.
- **Transcript lines are history, not current state.** A `grants` or `status` line records what the snapshot said when
  it printed, and a later sync doesn't rewrite scrollback. The shell therefore can't treat an old transcript as
  evidence about current grants, and it can't leave that transcript on show as if it were current once the fence
  holds.
- **A shell-level fence test comes before the wiring.** Terminal's own tests cover the snapshot, the projection and the
  refusal of legacy setters, but they can't see whether the shell covers the app. Before Terminal joins the shell, a
  shell test must drive each fenced state and show that Terminal isn't presented, that keys and touches don't reach its
  editor or scrollback, and that the first presentation after the fence clears uses a freshly synced snapshot.

### 4.2 Prompt integrity

An app can always draw something that looks like a prompt or a lock screen. The design makes a fake prompt grant
nothing, and gives the user a recognizable system strip and gesture to spot a fake lock screen.

- **System strip:** a strip that apps can never draw in, even in full-screen mode. It shows system state only.
- **Secure gesture:** PIN entry requires a system gesture that apps never receive. A lock screen drawn by an app cannot
  trigger the strip's secure state.
- While a prompt is up, app layers are dimmed, app input stops, and contacts already down are cancelled. Network
  traffic does not stop: an app that already has a network grant can keep using it, for open and new connections, while
  every new permission request is refused until the prompt closes.
- **A decision counts only if** all of these hold:
  - The trusted display backend attested full prompt presentation (`presented`) with a matching `content-digest`, and
    the prompt has stayed fully visible and unchanged for the minimum time since that `presented` timestamp.
  - Either one touch contact goes down strictly after both that minimum time and the `presented` `event-seq` barrier
    and comes up on the same button with no other contact, or an authenticated system accessibility service issues
    `accessible-activate` whose original trusted `action-time` and `event-seq` (never receipt time) satisfy the same
    dwell, button and barrier rules.
  - Before committing a grant, the decision handler verifies per-source completeness across all trusted event sources
    (display, focus, mode, input and accessibility) through the action's completion timestamp and `event-seq` watermark
    with no invalidation. Because an idle source produces no events on its own, the decision handler issues a
    completeness progress/heartbeat query to any source whose watermark trails the action, and that source confirms it
    has no earlier events up to the requested time and `event-seq` before advancing its watermark; if any source is
    stalled, unconfirmed or incomplete past the action time, the decision is rejected.
  - The decision binds to the request, button, app identity, focus/session epoch, `present-gen` and `content-digest`,
    and is consumed once by `authority`. Any delayed, reordered, ambiguous or superseded presentation evidence, or any
    change in content, focus, visibility, mode or input continuity up to that completion watermark, cancels it.
- **Covering the display spends the prompt's exposure, not the request.** When something else takes the whole
  display, as Open Flood takes the preview canvas, the trusted display channel reports the shell covered before the
  first covering frame. The authority then takes its prompt-change path with the digest it already holds, so
  `present-gen` moves on while presentation, an armed touch and any pending decision go. Time behind the covering
  surface can't count toward dwell, because nobody could see the prompt then. The shell's return draws the prompt
  first and attests the fresh generation afterwards, and only a whole new dwell can answer it.
- **A request is accepted only if** the app is in the foreground, had a recent user gesture, and is not in a cooldown.
- The system supplies the app name and all prompt wording. Text from an app is one quoted, length-limited line with
  control and direction-override characters removed.

`core/authority.aln` builds on two upstream modules. `os.consent_state` provides the prompt ledger states, the cooldown
backoff, the label sanitizer and the `ScanoutAuthority` display lock state machine. `os.ui_access` provides the
admission check for a new prompt (`os-ui-consent-admit-core`). The MobileOS additions are PIN verification with retry
lockout, service revocation barriers, tracking of touch contacts, completeness watermarks with idle-source heartbeats,
authenticated `accessible-activate`, `once` and `while in use` grants, and the prompt's SHA-256 `content-digest` and
`present-gen`. We do not write a second consent engine.

### 4.3 App identity

- An app id is bound to a publisher signing key. A signed manifest lists the capabilities the app may ask for.
- Storage and grants belong to the app id, never to a process slot.
- An update must have a higher version and a signature from the app's pinned publisher. A rotation certificate signed by
  the old key, the new key and the store can move the app to a new key. Uninstall deletes storage and grants.
- Milestone 1 apps are bundled under `app.*` ids, and system services use `sys.*` names. An installed package may not
  claim either, nor bare `sys`. Signature formats and verification come from upstream.

`core/pkg_sandbox.aln` and `apps/app_store.aln` implement manifests, signed install and update, publisher rotation,
uninstall and grants on an in-memory registry with a bundled test catalog. After an uninstall the registry keeps the
app's version and publisher, so an older version or another publisher cannot take its id. The preview does not use these
modules yet.

### 4.4 Screen capture guard

`core/screen_capture_guard.aln` is mobile-specific compositor policy: it composes the live authority, the verified
compositor presentation and the exact output frame into one verdict for screenshots and recorded frames. It owns
no device, no clock read and no encoder, and it is pure (`--caps none`). Upstream keeps the general pipeline;
this module keeps only the mobile question of whether these pixels may leave the compositor. Nothing calls it yet.

- **Every emission binds three live values.** A screenshot or recorded frame that returns `FRAME-CLEAR` names a
  live `CaptureAuthority` (locked from `auth/lock-fenced?`, plus revocation-pending, quarantined, session and
  focus epochs and the serialized host id), a verified `CapturePresentation` for that exact frame (present
  generation, content digest and event sequence, attested on scanout, with matching epochs and host), and a
  fresh `CaptureFrame` (strictly increasing frame id, with the presented generation and digest). Any missing,
  stale or unverified value fails closed to black or refusal, never to clear.
- **The fence is serialized and total.** One bound host owns the state. Consent and any in-flight or buffered
  output die at once on stop, lock, focus or session change, revocation, quarantine, host change and restart,
  and the fence generation advances so queued output under an old generation is discarded. A restart rebinds
  the host, drops consent and recording, and keeps the clock, screenshot gap and frame monotonicity. A restart
  with an invalid host id unbinds to the sentinel host that accepts nothing, and latched epochs move forward
  only, so an older or malformed epoch never replaces a valid latch. The restart authority must name the new
  host epochs correctly; a bogus huge epoch or frame id latches its mark forever until `capture-init`, which
  is the only recovery and which also drops both marks. A non-lock fence outranks a locked scene for the
  terminal reason, so a revocation or quarantine that ends a recording reports its own reason; a lock keeps
  the scene shade detail. A locked authority with malformed epochs reports the host error first; both fail
  closed.
- **Authority before clock.** The authority fence, host ownership and epoch checks run before the clock, so a
  bad clock never masks a lock or a revocation. The clock must be a `CLOCK-OK` `CLOCK-BOOTTIME` reading with
  a fresh non-regressing time; a monotonic reading, a clamped reading, an error status, a negative time and
  a regressing time are all refused. Revoking calls still revoke on a bad clock, without storing that time.
  A bad-clock refusal returns the settled state, so the fence it saw is enforced by later calls too, and it
  still remembers a newer verified fresh presentation sequence so an older token or sequence cannot record
  after it. A stale older epoch authority is refused and never emits a clear frame.
- **The indicator report names the exact frame.** The serialized host calls `record-ack-indicator` with the
  verified presentation of the exact output frame and only then `record-frame` with the same present
  generation, content digest and event sequence, with the indicator visible on that frame, in
  event-sequence order. A report for an earlier frame, an out-of-order or replayed sequence, or a frame
  whose generation or digest differs from the stored report fails closed to black or refusal, never to
  clear. The frame and presentation high-water marks never go back on a refusal. Every emitted black frame,
  including the last black frame that ends a recording and a secret screenshot or start refusal, consumes its
  frame id, its indicator report and one past its presentation sequence when verified and fresh, so the same
  presentation can never clear after a secret or terminal black frame, while a static clear at the same
  sequence still may with a new report. At the largest sequence the black frame latches the sequence
  exhausted instead of storing one past it, so no presentation clears again until capture-init; a restart
  keeps the latch. A stale older epoch snapshot consumes no id, report or sequence, so it
  can never poison a fresher epoch. Unverified evidence never moves the sequence mark. Every clear frame
  consumes its indicator report so one report never clears twice without a new report.
- **Consent dies in every phase.** An authenticated stop, lock, revocation fence or user refusal retires an
  unused consent token whether the recording is idle, armed, active or stopping, and the fence advances so
  queued output under the old generation is discarded. A refusal retires the token even when the clock is
  bad or the presentation is unverified or stale, so a declined token can never start a recording. Every
  emitted black frame consumes its frame id and, when verified and fresh, its presentation sequence, so an
  older report can never clear a newer frame again. A revocation or quarantine that ends a recording is
  recorded as `STOP-AUTHORITY`; only a lock is `STOP-LOCK`.

The guard checks for the 150-line and 3000-line limits, ASCII and formatting, and the gate registration sit
with the module. `tools/scripts/check_pre_push.aln` lists the guard in `ACCESS-FILES` because a mistake here
would show a locked, consented or secure surface it must not show.

## 5. Backend A: bare metal

`hal/a64/amhal_a64.aln` provides AMHAL-1 protocol codecs and state machines for VirtIO-GPU, VirtIO-Input and
VirtIO-Sound. Host tests exercise the adapter with synthetic device events and a fixed parity digest. The adapter's
landing commit records a standalone AArch64 test ELF run under QEMU. MobileOS bare-metal integration and the P6 QEMU
boot harness are unimplemented, and P6 has not run.

### 5.1 Running the shared userspace

- **Chosen: A1, a runtime port.** A compiler target whose platform layer calls AlienOS directly.
- **Rejected: A2, accepting Linux system calls in the kernel.** It is more than a call list. It would need Linux process
  entry (`auxv` stack), all six argument registers, register preservation, `getrandom`, restricted `mmap` rules, and a
  bridge to native IPC. A disposable unmerged lab spike may use it to answer a bring-up question, never exposed to
  untrusted apps and never merged.
- **Rejected: a Wasm interpreter in EL0,** because of its cost on rendering.

**Unproven** until gate K5 passes.

### 5.2 Kernel work required, all upstream

- **K1, live boot:** a real QEMU boot test, a correct launcher, a UART log, and startup of CPUs 1 to 3. Exit test: all
  four existing services report ready.
- **K2, devices:** VirtIO-GPU 2D and VirtIO-Input over MMIO, reusing the queue leaves from `unified_x64`.
- **K3, memory:** a page allocator, a wide address space with demand-zero paging, larger programs, multi-page shared
  objects with revoke, and per-domain limits that also charge page tables. Memory is never writable and executable.
- **K4, scheduling:** saved state per domain including FP and SIMD, a timer, preemption, and an idle CPU when all wait.
- **K5, runtime:** the A1 target runs a garbage-collected program with limits enforced.
- **K6, apps:** admission of signed apps beyond the four fixed services, IPC routes per instance, exit and reclaim, and
  process quotas.
- **K7, later:** VirtIO-Net and VirtIO-Snd for userspace.

At the pinned `ALIEN_REV`, upstream has a QEMU test for the K1 exit condition, and kernel drivers for VirtIO-GPU,
VirtIO-Input and VirtIO-Sound that are tested with a 256 x 256 framebuffer. MobileOS has not run any of K1 to K7.

### 5.3 Boards

Raspberry Pi 4 and 5 and PinePhone need new interrupt, display and storage drivers, and come after QEMU works. Pixel
hardware is not a Backend A target: its display, touch and modem have no open bare-metal description.

## 6. Backend B: Linux

`hal/linux/` provides DRM/KMS, evdev and ALSA PCM protocol codecs and state machines. The AMHAL-1 facade drives
the shell in a host-tested loopback with in-memory scanout and simulated device events. `hal/linux/init_linux.aln`
is the pure, capability-free (`--caps none`) Backend B PID 1 planner, policy and state machine (no filesystem or
process effects); `hal/linux/init_host.aln` is the provisional host-side diagnostic system adapter and entry point
(`scan-devices`, `linux-sys`, `init-linux-main`) whose only boot guard checks whether `/proc/self` is already
mounted and readable, so it refuses on an ordinary Linux host with `/proc` mounted and returns `-ENOSYS` for
privileged syscalls. It does not check `getpid() == 1`: PID 1 with `/proc` mounted is refused too, while a
non-PID-1 process without `/proc` is not refused by this guard. Duty 10 (PID 1 of the first pid namespace) remains open
for the future real static PID-1 `/init` runtime. That production binary replaces the adapter with a real syscall
adapter implementing the 10 safety obligations in `init_linux.aln` section 13. Host tests use a simulated
system; missing system calls fail closed. Live device access and the P5 QEMU boot harness remain unverified.
P5 has not run. `hal/linux/virtio_rng_entropy_policy.aln` is a pure Backend B boot-entropy policy that nothing calls:
it is not yet wired into `core/keychain.aln` or `core/authority.aln`.
P5 has not run.
`hal/linux/dm_verity_rootfs_policy.aln` is the pure (`--caps none`), unwired and host-tested Linux dm-verity rootfs
policy. Upstream `os.boot_ctl` and `os.boot_access` keep the A/B slot state, slot choice and anti-rollback records,
while this policy owns only the Linux side: it validates one closed dm-verity version 1 sha256 table, pins its root
digest to the signed active-slot metadata it is given, allows only `restart_on_corruption` or `panic_on_corruption`,
and admits a single verified rootfs with no fallback to an unverified or read-write rootfs; one-block data devices
are explicitly excluded. Admitting the table only binds the active slot's canonical mapper name, path, planned flags
and kernel device for `/` and orders the mount, so no operation or clean telemetry is allowed until a fresh whole
snapshot confirms that same mapper is actually mounted read-only as the root with observed flags that normalize to
the plan and with the effective root identity (mount id, root device major and minor, superblock) bound from that
snapshot. Every device id there, data, hash, mapper and the observed root major and minor, is the canonical Linux
major and minor packed as major times 1048576 plus minor (major 1 to 4095, minor 0 to 1048575, major 0 refused),
and the adapter feeds the snapshot from a stable read of the DM table and DM status (`DM_TABLE_STATUS`, `DM_DEV_STATUS`),
which return `dm_ioctl.event_nr`, `dm_ioctl.target_count` and `dm_ioctl.flags` plus the full dm-verity target table
parameters (root digest, salt, data and hash device numbers, status letter `V` or `C`) plus mountinfo and root stat,
re-read as the full `DM_TABLE_STATUS` target line and root digest alongside `DM_DEV_STATUS`, mountinfo and root stat to
confirm it did not move, failing closed when it cannot be read or changed, because a same-device table swap leaves
major:minor and mount id identical so only that full table and root digest re-read catches it. Neither ioctl returns a
table generation field. The confirmed mount stays in
the state, and corruption, a reloaded or changed live table, mapper or mount
(a read-write remount or an unmount included, and any contradictory unmounted evidence while awaiting the mount),
a missing target or an emergency lock latch quarantine for the rest
of the boot and demand an authority lock fence plus a durable recovery-reboot barrier, even when the clock is broken,
because that path stores no time. Normal calls instead need an exact `CLOCK-OK` `CLOCK_BOOTTIME` reading, and every
protected operation must carry a fresh whole snapshot as root evidence that fences on missing, incomplete or
unsupported evidence before the operation is admitted. One PID 1 integrity owner serializes every call and
holds the only authoritative state, which is deliberately not serializable for resume: a same-boot claim keyed by
the kernel boot generation means a restarted owner fences authority first, then attempts a bounded persistence of
the latched step, reason and boot generation to pre-allocated pstore, NVRAM or BCB, reboots into recovery when the
write completes, and halts in the current boot on failure or timeout rather than ever initializing a fresh,
unquarantined boot. A failed or timed-out persistence leaves no durable barrier and no healthy-boot marker that forces
recovery, so for the current boot the owner keeps the lock fence held, never clears the pending barrier and never enters
a normal unlocked session, and halts and stays locked with no unlocked operation until external recovery. This pure
`--caps none` policy has no bootloader or NVRAM write mechanism of its own, so a barrier record that is not persisted
before power loss or reboot does not survive it: if the platform bootloader and initramfs provide no out-of-band
rollback-protected barrier store or forced-recovery latch, the next boot starts empty from a fresh `dm-verity-init` on
the established slot and can lose the quarantine across an unrecorded reboot. Cross-reboot persistence therefore depends
on the host and bootloader persisting the barrier record, or failing to recovery when the durable store is unreadable,
and is lost otherwise. A slow or hung write never delays the fence or the reboot. PID 1 does not mount a
live dm-verity rootfs yet, so the policy is not a booted-system claim; its header lists what the future adapter owes.

Hardware privacy is split by device family, because one policy that tried to cover every sensor would end
up granting the weakest rules to all of them. `hal/linux/sensor_privacy_policy.aln` owns Linux IIO and IMU
streams, plus trusted proximity and ambient light. It's pure and capability-free, and no broker calls it
yet, so it doesn't close any hole in a running system today. The policy gives apps 0 Hz and revokes every
app stream and high-rate grant while the device is lock-fenced, while a PIN keypad, a secret field, a
biometric prompt or a consent dialog is up, during lockdown, and while Sensors Off is on. That fence
matters more than the rate caps, since a fast accelerometer or gyroscope can help recover taps on a
keypad. The shell names each secret surface separately, so closing a password field doesn't reopen the
sensors under its confirmation field. A foreground app otherwise gets at most 50 Hz in total for one
sensor, or 200 Hz with a grant bound to its current focus, and staggered or recreated listeners can't
add up to more than that. Its samples arrive coarsely quantized in batches that expire instead of
arriving late, while a focus change evicts grant-dependent streams and purges every pending batch. The
hard budget is 32 open streams, with 30 for apps and 2 reserved for trusted roles. Proximity stays
with the shell during a call and ambient light stays with the display role; neither one reaches an app.
Camera and microphone capture on V4L2 and ALSA belongs to a `camera_mic_privacy_policy`, and GNSS belongs
to a `location_privacy_policy`. Neither sibling exists in the tree yet, and the sensor policy isn't a
substitute for either. Upstream `os.hal_sensor` covers a different job, capture permits and power rails
for AlienOS endpoints, so the Linux policy doesn't copy it.

`hal/linux/power_button.aln` is the pure (`--caps none`) `KEY_POWER` policy. Every press on an unlocked screen asks for
a lock at once, also with a bad time or inside a damaged packet, and the HAL locks on the press by itself too. (Its raw
reader still rejects a malformed time before it looks at the key; a separate evdev change fixes that.) The policy then
measures the hold in exact microseconds, and 1.5 s asks for an orderly shutdown. Rules for the compositor that will
use it:

- **Lock order:** it feeds each record to the policy before the HAL, carries out the lock, and then sends `init` the one
  packet that `power-button-control-packet` names. `init` is also told when the HAL locked by itself.
- **Tick order:** it takes the tick time before it reads the queues empty, so a release that is still queued can never be
  missed and turn a short press into a shutdown.
- **Several key devices:** each has its own hold, clock and `SYN_DROPPED` state. They share one shutdown request, which
  comes once in the life of a compositor. After a compositor restart, `init` ignores a second one once it is stopping.
- **Bad times:** a press whose time is malformed, stale or later than the read starts no hold. A release or repeat
  without a press never moves the clock.

It is host-tested only: no compositor program feeds it events and ticks yet.

P5 has not run. `hal/linux/power_supply_thermal_throttle_policy.aln` is a pure safety policy only; no live sysfs
caller is wired yet. A confirmed stuck charger or any hard-off reading latches a shutdown that every later result
keeps re-emitting until the host explicitly confirms actuation, so a bad clock, a stale epoch or another fault can
never drop it. Emergency-call grace is non-renewable within one low-battery episode, expires on watchdog ticks, and
fails safe to shutdown whenever its clock, authority or confirmation cannot be trusted. Grace ends only on real
recovery (5 percent and 3450 mV), never on a 1 mV wobble, and fresh trusted charging above the hard floor pauses
expiry while retained allowance still bites when discharge resumes. A locked phone never charges
and never receives grace, even for an emergency call: grace opened before a lock is revoked with shutdown. JEITA
restore needs consecutive in-band samples on distinct trusted timestamps, and authority watermarks never move
backwards, even across refusals, while safety latches are checked before refusals.

`hal/linux/backup_transfer_policy.aln` is an unwired, pure Backend B policy for encrypted local and USB backup
and verified restore. The policy owns backup and restore admission plus the atomic staging state machine, and
performs no I/O or cryptography. The `usb_gadget_policy` name is reserved for the physical USB data role, while
`core/keychain.aln` owns key crypto. It doesn't reimplement the upstream vault backup: a future trusted broker
will move the bytes and pass live authority, the exact `CLOCK_BOOTTIME` read outcome, and PIN, confirmation and
key-derivation witnesses. A session keeps the destination and authority generation it was admitted under, so a
lock and unlock cycle ends it rather than resuming it, and a tick enforces its two hour deadline even when no
reply arrives. Confirmations name the exact manifest digest as well as the volume, so two archives on one USB
stick can't share one. Restore data stays in staging until the full stream, AEAD tag, manifest digest,
durability, the staged entries and the current backup opt-outs are confirmed, and only then does the policy
allow one atomic commit. The broker persists the session counter and spent-witness floors together after every
start, so a same-boot restart can't authorize a redelivered request again; it also reconciles any commit journal
and wipes leftover staging before admitting new work, because a commit reply arriving after a relock or the
deadline can't say whether the rename landed. A durable rename stays final, while one that never became durable
leaves an aborted restore whose staging gets wiped.

P5 has not run. `hal/linux/biometric_lockout_policy.aln` is the pure (`--caps none`) biometric lockout policy over `core/authority.aln` and `hal/linux/clock_base.aln`; it judges TEE match assertions and lockouts on `CLOCK_BOOTTIME` only, and an unlock needs the display backend's latched lock frame, while the display handoff for a biometric unlock remains to be wired into the authority.

`hal/linux/bluetooth_gatt_privacy_policy.aln` is an unwired pure Bluetooth LE policy, and no Bluetooth service calls it yet. It owns RPA rotation, scan fences, LE Secure Connections pairing and tuple-scoped per-app GATT allowances, bound to `core/authority.aln` and CLOCK-OK time. Prompts bind to the exact live app and epochs and GATT scope; bonds only follow authenticated completion on the same link and generation; a failed confirmation or an abandoned pairing leaves its link in teardown supervision, a successful one keeps the authenticated link tracked until a session opens, an ack drops it when the controller link is gone, or a fence or revoke supervises it, and every admission reserves one teardown slot so cleanup never refuses.

The design below describes the target.

`hal/linux/nfc_tap_privacy_policy.aln` is an unwired pure Backend B policy, and no NFC service calls it yet. It owns NFC
RF polling, HCE tap-to-pay admission and NDEF tag sanitization, and the future service keeps the Linux rfkill switches
itself. The policy keeps the field off whenever the live authority is lock-fenced, the display is not fully on, airplane mode is
active or the setting is off, so transit gets no lock-screen exception. A confirmed payment gets one token for at most 30
seconds on `CLOCK_BOOTTIME`, and every session ends in a step whose field-off teardown the future service must confirm
before another grant. Tag bytes that aren't strict well-known text or https records don't reach an app.
`hal/linux/factory_reset_wipe_policy.aln` is a pure Backend B policy (`--caps none`) that isn't wired into
PID 1 yet. It owns the ordered factory-reset state machine and its crash-resume barrier: fence and quiesce,
a durable wipe-pending marker outside `/data`, key slot destruction, discard and a clean reformat, and only
then clearing the marker and rebooting into locked first-boot setup. Each step needs its matching step-id
confirmed before the next one begins, and the owner passes the live authority with every reply, because the
user path starts unlocked and stage 1 is what establishes the lock. A success claimed beside an unlocked
phone confirms nothing, and while the wipe owns the phone without a fenced authority, the only effect on
offer is a lock, usually an emergency lock, fence and halt that also holds quarantine, the reboot and setup.
Ownership stays split three ways: `core/keychain.aln` owns key math, upstream `os.boot_ctl` owns A/B boot
slots, and the wipe policy owns the sequence that destroys user data.

A boot that finds the marker redoes all five steps and remembers the marker was read from disk, even though
nothing is confirmed in the new run yet. Only a confirmed stage 5 clears that memory, so a second power cut
during a resumed wipe or its quarantine resumes again instead of booting idle with unlocking allowed. Where a
cut ate the marker reply itself, the disk probe settles the boot: a stage 2 marker that landed unconfirmed
resumes the wipe, and a stage 5 clear that landed unconfirmed beside a fresh store reaches first-boot setup.
Only a record the owner can prove absent or fully cleared counts as absent. Setup can't finish on a bare call
either, since the owner must witness an enrolled PIN or boot credential it persisted durably, under an
authority that's still locked.
Three pieces the future PID 1 needs don't exist yet, so the header names them rather than pretending they're
wired. It needs a PIN re-check that works on an unlocked phone (`auth-verify-pin` refuses the right PIN there
today), plus a durable count of consecutive wrong PINs, because the authority's own counter returns to 0 at
five. PID 1 or the persistent settings store must also restore durable `security.auto_wipe_enabled` from
signed or otherwise authenticated non-volatile settings at boot, before arming or evaluating auto-wipe and
before offering an unlock. Today's settings module defaults that setting to false and drops it in migration,
so without the restore a reboot would silently turn auto-wipe off. The policy refuses an unrestored settings
state by name, and the phone stays locked until the owner can supply the real setting.

`hal/linux/recovery_auth_policy.aln` is the unwired, pure (`--caps none`) MobileOS HAL adapter over upstream
`os.recovery_auth_engine`. It duplicates no strong-auth, 72 hour, recovery-code, auto-wipe, or HMAC codec
logic: the adapter observes raw clock readings against the clock it owns, and one monotonicity rule binds
every attempt and session to the exact `core.authority` identity and epochs that opened it, so fences,
relocks, decode, and boot can never make an older snapshot usable again. A live wipe latch is terminal
across every entry point, and the durable store floor never lowers. The owner still makes the clock,
PIN-check, and persistent-store calls, and `core.authority` still needs a biometric and recovery handoff. Ordinary PIN
changes aren't supported until `core.authority` grows a PIN-change call, and every owed rotation needs a fresh salt.

- Our `init` is PID 1. It mounts the minimum, opens devices, and starts each role with only the descriptors it needs.
- **Display:** DRM/KMS atomic modesetting with dumb buffers, through `ioctl`. No Mesa, no Wayland.
- **Touch:** `/dev/input/event*` with multitouch protocol B, set to the monotonic clock.
- **Audio:** the ALSA PCM and control interfaces, owned by the `audio` role. Device-specific routing stays in the
  backend.
- **Direct kernel interfaces** instead of `libinput` and PipeWire. Alien binaries are static with no libc, so C
  libraries would add a libc to the trusted code. Device quirks, calibration and loss recovery stay behind the HAL, so
  a broker using those libraries can be added later without changing apps.
- **USB debugging:** `hal/linux/usb_debug_auth_policy.aln` is the pure (`--caps none`) policy for the debug
  daemon. It owns debug-daemon host-key authorization, challenge-response session gating, and key-store
  revocation, and nothing else: physical USB gadget functions and data-role admission belong to the separate
  `usb_gadget_policy`, so admitting a gadget function never authorizes a debug host. Debugging is off by
  default, needs developer mode plus a fresh single-use PIN proof in the current authority epoch, and any lock,
  before-first-unlock, or lockdown observation -- judged by the real `auth/lock-fenced?` over
  `core/authority.aln`, even with a bad clock -- turns it off and kills every session, challenge, and prompt.
  A host first proves possession of its Ed25519 or RSA-PSS key against a policy-derived 256-bit challenge whose
  strictly increasing id makes replay impossible across reconnects, and only then can an unknown host reach a
  30-second interactive prompt showing its exact SHA-256 fingerprint. At most 16 hosts are stored, stored
  hosts expire after seven days without use on `CLOCK_BOOTTIME`, signature failures are rate limited per host
  and globally, and revoke-all empties the key table without needing a clock. The socket, the CSPRNG, signature
  verification, and the prompt UI stay with the caller, and no debug daemon runs yet.
- **USB-C accessory and data-role policy:** `hal/linux/usb_c_accessory_policy.aln` is the standalone pure
  (`--caps none`) Linux PAL policy for general USB-C data-role admission, and it is ready for future `typec` and
  `usb_gadget` backend wiring. It owns which ports may enumerate data, which class may survive a lock, which
  prompt may enable a mode, and which teardown must be confirmed first. Every port boots as
  `USB-MODE-CHARGE-ONLY` with data lines disabled, and so does every unknown descriptor and every BFU,
  lockdown, quarantine, or revocation observation. An unknown descriptor, or a new descriptor arriving while
  data is live, fences that port instead of being refused in place: refusing while the port stays enumerated
  would leave data on. While locked, no new accessory is enumerated or authorized, and an already-authorized
  passive audio headset from the same unlocked session may survive a plain AFU lock only with its exact
  `(port-id, conn-gen, serial-hash)` and a single-class `CLASS-AUDIO` mask, while HID, storage, MTP, network,
  and Alt-Mode tear down at once. Any data mode needs an unlocked, non-BFU, non-lockdown, non-quarantined
  `AuthorityState` over `core/authority.aln` (a plain lock keeps the audio survivor, while a pending
  revocation, owed teardown, or display quarantine fences everything), an exact
  `(port-id, conn-gen, vid, pid, class-mask, serial-hash)` binding, and explicit live consent bound to
  `(prompt-nonce, session-epoch, focus-epoch, barrier-gen, conn-gen, requested-mode)` inside a 30-second
  `CLOCK_BOOTTIME` window from `hal/linux/clock_base.aln`; a composite descriptor such as
  `CLASS-AUDIO | CLASS-HID` is granted only when consent names that exact mask. Reconnecting a port drops
  its prompt, so a swapped device is probed again instead of spending a prompt issued for another device.
  Every disconnect, downgrade, lock, BFU, lockdown, quarantine, and revocation sets `teardown-pending` with a
  fresh generation, and no data is enabled until `usb-c-confirm-teardown` confirms the exact
  `(port-id, teardown-gen)`. Seen session, focus, and barrier watermarks never move back; a newer observed
  session or barrier with data still enabled means a lock or revocation was missed, so every data mode tears
  down at once. A bad clock never keeps data alive, and a charge-only request downgrades a live port instead
  of reporting success while data stays on. Lifecycle events are epoch-bound: the caller passes the
  authority's current `session-epoch` as the third `usb-c-lifecycle` argument, so a `USB-C-EVENT-LOCK`
  always names its episode exactly (`core/authority.aln` advances the epoch on lock and keeps it on unlock)
  and the poll and the signal of one episode commute in either order. A signal at or below the highest
  observed unlocked epoch is a late signal from an already-unlocked episode and is ignored; a signal at the
  latched lock epoch is the same episode and is idempotent; a signal above it is a genuinely new episode, so
  the next unlock always succeeds and a saved pre-lock snapshot is refused as stale for every later operation.
  `USB-C-EVENT-SLEEP` and `USB-C-EVENT-SHUTDOWN` always tear down every port, including passive audio, and
  latch locked. The teardown counter never wraps: once the largest generation has been consumed the counter
  is exhausted and stays fail-closed, so a fresh disconnect or downgrade reports `USB-C-ERR-FULL` instead of
  reusing the largest generation.
- **Modem and Wi-Fi:** ModemManager and NetworkManager as separate daemons over D-Bus. Optional, sandboxed, and not in
  Milestone 1.
  `hal/linux/wifi_probe_privacy_policy.aln` already holds the pure Wi-Fi rules that daemon must obey: wildcard probes from a rotating random MAC, one stable MAC per saved SSID, and a WPA3/PMF floor that refuses downgrades. Joining is two steps: `wifi-join` authorizes only and `wifi-complete-join` enrolls or ratchets after the handshake. Scan records name their epoch, so a late callback cannot leak into the next listener's buffer. Policy state is volatile across a host restart; `wifi-init` starts empty.
- **App sandbox:** separate mount, PID, IPC and network namespaces set up by PID 1, an unprivileged user id,
  `no_new_privs`, a seccomp allow-list that also blocks new namespaces, and cgroup limits on memory and process count.
  System roles are protected from the out-of-memory killer.
- **Media decoding:** `hal/linux/media_codec_sandbox_policy.aln` is the unwired, pure Backend B policy for
  untrusted bitstreams. It admits only a closed list of software codecs into one-shot, zero-network,
  seccomp-restricted workers with bounded memory, input, output and time, drains them on any lock fence, and
  quarantines pairs that keep crashing. A broker that wires it must pass the current `AuthorityState` (never
  a cached copy) on every call and bind each worker to the authority session and focus epochs at spawn, so a
  pre-lock job can never complete after an unlock; the broker must also derive the worker id, app id, codec
  and connection identity for every reply from its spawn-bound connection rather than from reply-payload
  fields. `CLOCK_BOOTTIME` counts suspended time, and only `CLOCK-OK` readings admit or accept work: two
  healthy readings in the same millisecond are both accepted, while a backwards, wrong-clock, refused or
  unanchored reading fences every worker with `CODEC-TEARDOWN-BAD-CLOCK` instead of freezing its deadlines.
  A clock that keeps returning the same valid millisecond forever is still readable by the policy alone, so
  the broker must run an independent watchdog that fences workers when uptime stops advancing. `cgroup_limits_policy`
  owns the Linux cgroup writes that carry out those bounds, `alsa_audio_routing_policy` owns audio sink
  routing for decoded samples, and `media_codec_sandbox_policy` owns the isolated codec worker lifecycle and
  bitstream admission. No broker calls it yet, so the hosted namespaces, seccomp profile and cgroup teardown
  remain open work.
- **App package images:** `dm_verity_rootfs_policy` (planned) protects the read-only system rootfs block device,
  `fs_verity_integrity_policy` (planned) protects individual immutable app and model files via kernel fs-verity digests,
  `pkg_mount_policy` protects sealed read-only SquashFS/EROFS loop mounts for isolated app packages, and
  `core/pkg_sandbox.aln` alone owns installed package versions and trust. `hal/linux/pkg_mount_policy.aln` is a pure
  policy with host tests. Nothing calls it yet.
- **Trust statement:** Linux, device firmware and DMA-capable peripherals are trusted. A kernel exploit defeats the
  capability model.

### 6.1 Devices, in order

1. QEMU AArch64 with a stock Linux kernel and `virtio-gpu`. Real DRM/KMS and evdev paths, testable in CI.
2. PinePhone Pro and Raspberry Pi with a touchscreen, on mainline Linux.
3. Fairphone, on mainline or vendor kernels.
4. Pixel with an unlocked bootloader and the vendor GKI kernel. **Unproven:** display bring-up depends on vendor modules
   that expect Android userspace, and the modem needs a proprietary interface. No claim until it boots.

### 6.2 Mode selection, single-device input, and bridge scratch

- **Portrait 1080x2400 rejection policy:** hardware mode selection (`drm-decode-modeinfo`, `drm-pick-modeinfo`)
  and the HAL modeset (`hal-linux-mode-change`) REJECT modes wider than 1080 or taller than 2400,
  never clamp them, while lower-level `drm-set-mode` and `drm-mode-valid?` retain the
  `4096x4096` DRM driver cap. A 1280x800-only connector returns nil, whereas QEMU's multi-mode list (for example
  1920x1080, 1280x800, 1024x768, 800x600) falls back to 1024x768 (preferred or first usable within bounds).
  Only mock init (`hal-linux-init-custom` via `normalize-viewport`) clamps to 1080x2400 for headless CI.
  Mode selection also reconciles the `GETCONNECTOR` mode count against the buffer capacity first
  (`drm-pick-connector-modeinfo`). A count past the whole records that fit refuses selection, so the
  caller retries with a larger buffer, and stale capacity past the count is never read.
- **Single-device input bridge:** one evdev device is decoded by `hal/linux/evdev_input.aln`, either as a
  Protocol B touchscreen (`ABS_MT_SLOT`/`ABS_MT_TRACKING_ID`/`ABS_MT_POSITION_X/Y`) or as keys
  (`EV_KEY`, including `KEY_POWER`). `evdev-step-device-read-tracked` assembles whole packets across reads (the caller
  threads its carry and dropping flag through every read, while `evdev-step-device-read`
  wraps it for one read and starts out of dropping). It drops malformed or oversized input fail-closed, preserves every `KEY_POWER` press, and resyncs from
  a single-device full-slot `EVIOCGMTSLOTS` snapshot that refuses short axis lists instead of reusing
  stale coordinates. Joining several devices and converting a tablet pointer into a touch slot are
  split to a dedicated follow-up ticket; no multi-device claim is made here.
- **Single-device packet bound:** `EVDEV-MAX-PACKET-EVENTS` is 512, counting the closing
  `SYN_REPORT`. `evdev-step-device-read-tracked` checks each packet on its own, because one read can
  finish a packet and start the next, so carry plus read as a whole describes neither. Packet
  acceptance and preserved `KEY_POWER` press counts therefore do not depend on how a valid stream is
  split at record boundaries. Drop notifications are not split-invariant, though: an over-long packet
  can re-signal the loss as later reads discard more of it. The 256-record cap
  still bounds one raw read and one typed feed, which means a caller drains a longer packet in
  chunks with `evdev-take-packet`. A malformed read uses `raw-ends-at-valid-syn?` to settle the
  boundary in both directions (`len(raw) = rc`, `rc >= 24`, `rc % 24 = 0`, and a valid final `SYN_REPORT` with value
  0 or 1 and a valid timestamp). Losing input and recovering from it are separate records with
  separate private tags. Discarded data that no delimiter has closed yields a bare loss
  notification, so reducer recovery stands and snapshots stay refused, while the real
  `SYN_REPORT` that exits dropping earns the completion that lets the final snapshot follow. A
  disconnect or an over-cap read is terminal rather than dropping, and `keep = nil` leaves no tail
  behind its completed loss, and discarding a queue that already ends at that completion
  preserves it instead of stranding recovery.
- **What real wiring still owes:** the reducer can't see reader-owned records, so the bridge must
  report input pending while a carry remains or a read step hasn't been fed yet. Classification
  from bitmaps alone also can't tell a direct touchscreen from an indirect tablet. Before any
  real device is routed, the bridge must read `EVIOCGPROP` and require `INPUT_PROP_DIRECT` for
  touch or `INPUT_PROP_POINTER` for a future pointer conversion, which this module doesn't
  implement today. A resync snapshot must match the declared slot range exactly, apart from the
  canonical padding to 16 slots with every padded tracking ID inactive (-1), because a longer
  list or a live padded ID came from another device or probe. The snapshot is validated before
  any contact is cancelled, so a refused snapshot changes no snapshot or recovery state.
- **Synthetic loss has no time, kernel loss does:** reader loss and reader completion carry
  separate private tags alongside their (-1, -1) stamp. The `EvdevEvent` constructor isn't
  exported and `input_event` bytes have nowhere to put either tag, so the lossless LP64 decoder
  can return that stamp without ever minting synthetic loss or completion.
  Tagged records neither advance the evdev clock nor compare `now-ms` with kernel packets queued
  behind a stall. A raw `SYN_REPORT` stamped (-1, -1) is just malformed input, and recovery stands. A
  real kernel `SYN_DROPPED` and the `SYN_REPORT` that ends recovery carry monotonic kernel times
  instead, so both obey the clock and advance it, and a regressed or pre-session report is rejected.
- **Bridge scratch (73728 bytes):** [0..53248) holds DRM/EVDEV/ALSA ioctl structs, id arrays, and mode
  arrays; [53248..56320) holds the 384-entry pollfd array (3072 bytes, 8 bytes per `struct pollfd`);
  [56320..73728) holds the ALSA PCM period buffer (17408 bytes, fitting the 16384-byte max period).
  The 384-fd poll budget covers evdev inputs, DRM, ALSA, IPC sockets, and signalfd with headroom.

### 6.3 Later: Linux as an untrusted island

AlienOS could run at EL2 with Linux as a guest that owns only drivers. AMHAL-1 would keep its messages and change its
transport. This is a direction, not a commitment, and it has two hard parts:

- **DMA isolation** needs an SMMU or stage-2 control.
- **Trusted input and display.** If the guest drives the panel or the touch controller, it can fake both what the user
  sees and what they tap. AlienOS would have to own those devices during prompts and PIN entry.

## 7. Backend W: browser preview

- The core, the compositor and the four preview apps compile to one Wasm32 module with zero imports. The page blits
  compositor RGBA bytes to a canvas via `putImageData` unchanged, and never draws text or shapes with Canvas2D. Pointer
  events become touch frames.
- The page simulates the trusted host channels it uses: display confirmation (`step_presented`, `step_presented_frame`,
  plus `step_display_covered` before Open Flood takes the canvas), monotonic host ticks and wall clock readings
  (`step_host_tick`, `step_wall_clock`), the Preview A11y button (`step_a11y`), source heartbeats, and service
  revocation replies. Neither tick runs while the game covers the canvas, and the shell's return takes a fresh
  wall reading before it draws, so covered time earns no dwell and dates no calendar. None of them is hardware
  KMS/DRM scanout or an OS-authenticated service.
- Headless parity tests drive the same scripted trace through the native shell and the Backend W Wasm32 entry.
- A separate Wasm32 entry exercises the keyboard and gesture modules in parity tests. The preview page loads the
  shell entry first and the Open Flood entry only when the visitor asks to play.
- It is not a security boundary. The preview relies on the browser's isolation, not ours.

## 8. Gates

Gates fail closed. A gate that cannot run reports SKIP, never PASS, and a stage is complete only with zero SKIP,
except for the board-only 1080 x 2400 half of P1 noted below.

- **P1, frame cost:** a pinned runner replays a recorded list scroll and an app-open animation against a fixed expected
  frame schedule (60 Hz, period 1000/60 ms = 16.667 ms, 0.5 ms vsync jitter tolerance). Report p50 and p99
  raster-plus-copy time and the count of missing or late expected frames across the full trace (including stalls and
  trace end).
  - Pass at 360 x 800: p99 raster-plus-copy at or below 16.0 ms in the browser preview and on the CI host (does not
    claim 60 Hz scanout on a phone). On headless hosts without a live browser or GPU, `tests/test_p1_frame_cost.aln`
    measures CPU software-render plus Wasm32 host frame cost at 360 x 800 (native x86-64 and headless Node.js Wasm32
    paced at 60 Hz), and explicitly reports `[SKIP]` for phone-class 1080 x 2400 hardware scanout and live browser
    `putImageData`/GPU presentation.
  - Pass at 1080 x 2400: p99 raster-plus-copy at or below 16.0 ms and under 1% missing or late expected 60 Hz frames on
    a named phone-class board (such as PinePhone Pro or Raspberry Pi 4/5). QEMU numbers do not count. Until a board is
    measured, this half reports `[SKIP]` and blocks only the 60 Hz hardware scanout claim, not a stage.
- **P2, replay:** identical canonical state and pre-host 32-bit RGBA frame hashes for each fixture across the targets
  the stage has.
- **P3, decoding:** explicit bounds per message in the decoder, checked by mutation tests that verify rejection with no
  trap and no state change (mutation testing is a regression check, not a standalone proof of totality).
- **P4, consent:** property tests over event sequences: no grant without a decision that meets Section 4.2 (including
  invalidations delayed before sequence assignment as well as during delivery, delayed pre-dwell activation, delayed
  decisions arriving after focus loss/regain or lock/unlock, reordered and superseded presentation evidence,
  app-forged accessible actions, and idle event sources that must confirm completeness via progress/heartbeat queries
  before a grant can commit), and no effect after revocation completes. A proof of the state machine is a later goal,
  tracked upstream.
- **P5, Backend B boot:** QEMU with a fixed RTC (`-rtc base=2026-01-01,clock=vm`), stock Linux, our PID 1. A scripted
  touch trace unlocks, opens Notes, types a line and returns home. QEMU screendumps captured at those four settled
  checkpoints are normalized to 32-bit RGBA with the status-strip clock masked, and compared against a P5 capture
  oracle (distinct from P2 pure-core hashes). Time limit 120 s.
- **P6, Backend A boot:** the P5 scenario and capture oracle on `unified_a64`.
- **P7, isolation:** a hostile bundled app must fail at each of these:
  - read or draw over another surface, or leave an unretired buffer on scanout after exit
  - forge input, a decision, or a system accessible action
  - change a buffer after it was validated
  - exceed its memory, process, queue or raster limits, or stall a prompt
  - use a capability after revocation, including racing with effect commit, a live stream, broker timeout/quarantine,
    delayed broker notification exercised during lock/focus-loss/`authority`/compositor restart transitions

P5 and P6 inject touch through the emulated device and read frames from QEMU screendump, so no production build
contains an input-injection or screenshot-capture API.

### 8.1 Status

`make test-suite` runs the tests named here on x86-64 in CI, with the Wasm32 parts in Node.js.

- **P1, partly tested:** `tests/test_p1_frame_cost.aln` paces a scripted 200-frame trace at 360 x 800 (opening apps, a
  drag in Notes, a prompt and a lock), native and in headless Wasm32. It requires p99 below 16.0 ms and no late frame.
  It does not use the recorded scroll and animation described above yet. Live browser presentation and phone-class
  scanout report `[SKIP]`.
- **P2, tested on x86-64 and Wasm32:** `tests/test_p1_determinism.aln` and `tests/test_p2_render.aln` check state and
  rendering on x86-64. `tests/test_wasm_parity.aln` compares both targets at scripted checkpoints. Most standalone modules
  have their own parity check. `tests/workers/test_terminal_surface_v1.aln` compares Terminal wire bytes and rendered
  RGBA pixels on x86-64 and Wasm32. The two HAL adapters have no native-versus-Wasm32 check. The A64 adapter compares
  a fixed parity digest. The shell flows of P2 do not run on AArch64.
- **P3, tested:** `tests/test_p1_determinism.aln` round-trips the implemented codecs, applies nine wire mutations and
  checks that a decode error leaves the state unchanged. Despite its name, `tests/test_p3_authority.aln` checks the
  lock, PIN entry, revocation and the shared lock rule.
- **P4, tested:** `tests/test_p4_consent.aln` checks exact refusal codes and sweeps 24 adversarial event schedules.
- **Toolchain portability, groundwork only:** the Makefile, both hooks, the pre-push gate and its library lookup,
  the orphan checker and the Wasm32 parity suite resolve one `.exe` or plain suffix from the four Alien programs
  present, and the parity suite reads a quoted, semicolon-separated Windows `PATH` and keeps its temporary
  directories inside the Alien runtime. `tests/ci/test_toolchain_suffix.aln` runs those recipes, hooks and gates
  against stand-in and pinned toolchains under `.exe` names. The recipes, hooks and gates are still POSIX and
  need MSYS2 or Git Bash on Windows, hook modes stay strict and fail closed there, and the pinned `ALIEN_REV` has
  not been proven running the hooks or the full gates natively on Windows. This gate status therefore claims no
  native Windows support.
- **P5, capture oracle only:** `hal/linux/p5_capture_oracle.aln` is the pure PPM P6 screendump normalizer, status-strip clock mask and 4-checkpoint oracle, verified by `tests/linux/test_p5_capture_oracle.aln` against real rendered 360 x 800 frames. It rejects malformed or wrong-length frames fail-closed and records only the four pinned MOS-P5-CAPTURE-V1 digests. Home carries an unmasked HH:MM:SS clock below the strip, so the two Home pins hold only for the fixed 2026-01-01 schedule; the two Notes pins do not depend on capture time. The older `tests/test_p5_boot_harness.aln` oracle uses `mobileos-p5-capture-v1` with stale fill `020617ff` and is not directly comparable. The live QEMU AArch64 stock-Linux PID 1 boot run itself remains unrun. P5 has not run.
- **P6:** not implemented or run.
- **P7, in-process harness tested; live execution open:** `apps/hostile_p7.aln` emits adversarial wires and
  forged-call inputs for the five attack classes, and `tests/workers/test_p7_isolation_harness.aln` runs them
  through the real broker, surface, authority, sandbox, net and shell modules in one process, on native,
  Wasm32 and AArch64 (the sweep digest is byte-identical on all three). The harness proves in-process
  policy: forged generations, epochs and claims are refused with exact codes, including a frame submitted
  while the app is no longer in front; rendering is clipped to the app viewport (checked pixel by pixel
  at the viewport edges, not by accept codes), and damage hints outside the viewport are dropped while a
  buffer mutated after validation yields no hints; a buffer mutated after validation cannot be placed,
  drawn or painted; budget, quota, prompt-stall and watchdog abuse accrue on the live broker path to
  quarantine; and grant use, net commit and stream charge after lock, focus loss, authority restart,
  relaunch (grant generation), stale-authority reuse and revocation are refused. Every sweep step runs in a fresh world, so no quarantine poisons later steps. The
  older `tests/test_p7_isolation.aln` still covers read-back and channel cases that need real processes.
  What the harness does not prove: live multi-process or QEMU isolation, memory shared between processes
  (the TOCTOU rows simulate the shared buffer in one process), real input channels, or phone-class
  scanout. That live Backend A and B execution remains a later M1b gate.

## 9. Repository rules

- Userspace is `.aln`. Typed Alien-S is only for device, kernel and C-ABI boundaries.
- Non-Alien code has one home each: page glue in `hal/web/`, boot assembly and linker scripts in `hal/bare/`, which does
  not exist yet. Together they may hold 600 lines and 48 KiB in Milestone 1, with at most 240 bytes per line.
- General improvements go to `alienlang/alien` first. This repo then moves `ALIEN_REV` forward.
- Repository layout includes `core/`, `apps/`, `hal/`, `tests/`, `tools/`, and `docs/`.
- `make check` runs the hygiene gate and compile-checks every source. `make test-suite` runs the product tests, and
  `make test-gate` tests the gate itself. The [README](../README.md#development) describes these commands and the CI
  workflows.

## 10. Milestone 1

Each stage is useful alone, so kernel delays cannot block the userspace.

- **M1a, preview:** lock screen, launcher, gestures, keyboard, a permission prompt, Notes, Terminal and AlienBrowser.
  Terminal is a sandboxed Alien prompt over the app's own storage, not a host shell. AlienBrowser opens bundled pages.
  Gates P1 (360 x 800), P2 (Wasm32 and x86-64), P3 and P4.
- **M1b, Linux:** the same userspace on QEMU AArch64 with Linux. Adds P2 on AArch64, P5 and P7.
- **M1c, bare metal:** the same userspace on `unified_a64`. Needs K1 to K6. Adds P2 on A1, P6, and P7 on Backend A.

Where each stage stands:

- **M1a is in progress.** The preview has the lock screen, launcher, permission prompt, Notes and the keyboard in Notes.
  Gestures, Terminal and AlienBrowser have tested modules that the preview does not use yet. Terminal runs built-in
  commands in memory, without app storage. P1 still skips live browser presentation.
- **M1b has only the host-tested adapters** in `hal/linux/`. None of its added gates is implemented.
- **M1c has only the host-tested adapter** in `hal/a64/`. None of its added gates is implemented.

M1c carries the most risk. If K5 fails, the fallback is a Typed Alien-S compositor on bare metal. That would break the
single-userspace goal and needs a new design review.

## 11. UI Subsystem Guides

Subsystem guides with animated `360 x 800` RGBA captures cover every UI-bearing area of MobileOS:

- [Alien Design System, Transitions and Interactive Gestures](design-and-motion.md)
- [Alien Arcade: 2D HDR and 3D Mobile Games](arcade-and-games.md)
- [Shell, Multi-Window Launcher, IME and Gestures](launcher-wm-and-shell.md) (plus the live
  [Wasm32 GitHub Pages preview](https://alienlang.github.io/mobileos/))
- [Browser, Comms and Media Apps](apps-browser-comms-media.md)
- [Terminal, Files, Clock/Calendar, App Store and Settings](apps-productivity-and-system.md)
- [Android APK Transpilation (AlienDroid-Lite)](android-apk-transpilation.md)
