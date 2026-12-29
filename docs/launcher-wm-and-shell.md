# Shell, Multi-Window Launcher, IME and Gestures

AlienMobile OS owns the trusted visual chrome (lock screen, system status strip, capability prompts, on-screen
keyboard, and system overlays) inside pure `--caps none` Alien modules verified for bit-identical native x86-64 and
zero-import Wasm32 replay parity (AArch64 parity is planned for M1b/M1c).

**Status:** `core/shell.aln`, `core/authority.aln`, `core/raster.aln`, and `core/ime.aln` (inside Notes) run live in
the `hal/web/` Wasm32 preview. `apps/launcher_wm.aln`, `core/window_mgr.aln`, and `core/gestures.aln` are standalone
host-tested modules (with Wasm32 parity tests for IME and gestures) not yet connected to the preview shell.

<p>
  <img alt="AlienMobile OS shell, launcher, split-screen WM and system overlay showcase" src="assets/mobileos-launcher-wm.gif" width="380">
</p>

## System Shell and Lock Isolation (`core/shell.aln`, `core/authority.aln`)

- **Lock Screen and PIN Isolation:** `core/shell.aln` renders the lock screen PIN keypad and tracks PIN contact
  ownership separately from app contacts. Unlock transitions require a scanout-attested lock frame and neutral
  handoff frame via `core/authority.aln` (`os.consent_state`), enforcing retry lockout and immediate lock fencing
  (`lock-fenced?`).
- **Capability Prompts:** Permission prompts are drawn directly by the shell above app surfaces, bound to the prompt's
  `present-gen` counter, SHA-256 `content-digest` (covering text and button geometry), focus/session epochs, and a
  minimum 500 ms dwell time before `ALLOW` can take effect.
- **Accessibility Tree:** `shell-a11y-tree` builds a deterministic `core/a11y.aln` (`os.a11y`) node tree from the exact
  same layout coordinates used for rendering and hit testing, ensuring visual labels, touch targets, and screen-reader
  actions never diverge.

## Multi-Window Launcher and Window Manager (`apps/launcher_wm.aln`, `core/window_mgr.aln`)

- **Home Grid, Dock and Widgets:** `apps/launcher_wm.aln` composes a paged widget strip (`os.widget_host`), app grid,
  quick actions, and bottom dock over a `360 x 800` viewport.
- **Z-Layer Enforcement and Split-Screen:** `core/window_mgr.aln` enforces strict z-ordering where trusted
  `Z-LAYER-SYSTEM` overlays (Quick Settings, lock screen, consent prompts) always sit above `Z-LAYER-APP` windows.
  `launcher-enter-split-top2` tiles the top two apps in `LAYOUT-SPLIT-V` with a draggable divider and explicit focus
  epochs.
- **Recents Overview:** Paged overview cards support swipe-to-dismiss and direct focus switching without leaking
  sensitive surfaces across lock boundaries.

## Software Compositor, IME and Gestures (`core/raster.aln`, `core/ime.aln`, `core/gestures.aln`)

- **Deterministic 32-bit RGBA Rasterizer:** `core/raster.aln` delegates shapes, icons, and display-list ops to
  upstream `os.raster_2d` and `os.ui_font`, adding allocation-free `-noalloc!` drawing paths and `0xFF202020` replay
  masking for external pixel-buffer attachments. `hal/web/wasm_entry.aln` renders through `dl-exec-u8!` in horizontal
  strips so native x86-64 and Wasm32 frames match bit-for-bit (gate P2).
- **On-Screen Keyboard (IME):** `core/ime.aln` (`os.ime`) provides a pure-Alien QWERTY/symbol keyboard driven by the
  shell when an app text field requests input (visible live in Notes on the
  [Wasm32 preview](https://alienlang.github.io/mobileos/)). Contact ownership stays pinned to the keyboard across
  dismissal, focus loss, and lock until finger release.
- **Touch Gestures:** `core/gestures.aln` (`os.gestures`) classifies taps, long-presses, drags, and directional swipes
  in fixed-point `1/256` dip coordinates (`AMHAL-1`), verified for native-vs-Wasm32 parity via
  `hal/web/wasm_ime_gestures.aln`.

## Related Tests and Modules

- Source: [core/shell.aln](../core/shell.aln), [core/authority.aln](../core/authority.aln),
  [core/raster.aln](../core/raster.aln), [core/window_mgr.aln](../core/window_mgr.aln),
  [apps/launcher_wm.aln](../apps/launcher_wm.aln), [core/ime.aln](../core/ime.aln),
  [core/gestures.aln](../core/gestures.aln)
- Tests: [tests/test_p2_render.aln](../tests/test_p2_render.aln),
  [tests/test_p4_consent.aln](../tests/test_p4_consent.aln),
  [tests/test_launcher_wm.aln](../tests/test_launcher_wm.aln),
  [tests/test_ime_gestures.aln](../tests/test_ime_gestures.aln)
