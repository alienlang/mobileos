# Browser, Comms and Media Apps

The rich content and sensor apps in `apps/` are written in pure `--caps none` Alien with zero ambient network,
storage, microphone, or camera access. Each app renders directly to `360 x 800` RGBA surfaces through `core/raster.aln`
and emits typed effects or authority checks whenever a privileged capability is required.

**Status:** `apps/browser.aln`, `apps/comms.aln`, and `apps/media.aln` are standalone host-tested modules and are not
yet wired into the `hal/web/` Wasm32 preview shell. Network fetches and camera hardware are simulated in pure Alien
with zero host sensor FFI.

<p>
  <img alt="AlienMobile OS Browser, Comms and Media apps showcase" src="assets/mobileos-browser-comms-media.gif" width="380">
</p>

## Mobile AlienBrowser (`apps/browser.aln`)

- **Upstream HTML5 and Markdown Engine:** Imports upstream `browser.*`, `html5`, and `doc.markdown*` libraries at
  `ALIEN_REV` for URL validation (`browser.sec_url`), HTML entity decoding, block parsing, and deterministic text/link
  layout.
- **Zero-Ambient Networking:** Built-in `about:*` pages (`about:home`, `about:mobileos`, `about:privacy`,
  `about:guide`, `about:notes`) render offline with clickable rounded link pills, code blocks, and smooth scrolling.
  Any `https://` navigation emits `EFFECT-REQUEST-CAP-NETWORK` / `EFFECT-FETCH-HTTPS` bound to an active network grant,
  focus epoch, and session epoch; `browser-sync-authority` evicts remote content immediately when the device locks or a
  grant is revoked.
- **Origin Inspector and Status Chrome:** Displays canonical origin badges (`OFFLINE`, `TLS`, `CAP BLOCKED`) and
  navigation history controls (`<`, `>`, reload, home) with deterministic link hitboxes.
- **App-Surface v1 Frames:** `browser-encode-surface-v1` encodes the browser as one `core/app_surface.aln` message for
  any viewport, within the default frame budget. `browser-tap-surface-v1` opens only links that the frame shows.
  Locked, background, prompted or revoked states give one fixed frame without page data and ignore taps. Call
  `browser-fit-surface-v1` once per viewport size, then scroll with `browser-scroll` or `browser-key`. Navigation and
  replies keep that fit.

## Comms and Encrypted Messaging (`apps/comms.aln`, `core/comms_store.aln`)

- **Contacts and Threads UI:** Renders a tabbed Contacts directory (with favorites and search) and a Messages view
  with thread previews, explicit recipient headers (`TO: <name> <handle>`), quick-reply chips, and a message composer.
- **Capability-Gated Delivery and Lock Fence:** Sending external messages requires explicit send capabilities;
  missing capabilities surface an inline refusal banner (`CAP-SMS-SEND REQUIRED`) instead of silently dropping or
  sending. `comms-sync-authority` binds every read and write to `core/authority.aln`'s shared `lock-fenced?` rule.
- **Encrypted Local Store:** Backed by `core/comms_store.aln` (delegating to upstream `os.comms_store` with key
  rotation and authenticated storage records).

## Media, Audio Synth and Presentation-Gated Simulated Camera (`apps/media.aln`)

- **Audio Synthesizer and Player:** Pure-Alien waveform synthesizer (`TRACK-TRIANGLE`, `TRACK-CHORD`, `TRACK-SQUARE`,
  `TRACK-PULSE`) with play/pause, track switching, volume, and mute controls gated by audio capability state.
- **Presentation-Gated On-Screen Privacy Indicator:** Built on upstream `os.media`, `os.media_ops`, `os.media_session`,
  and `os.media_sm` with a simulated viewfinder and zero hardware sensor FFI. The camera state machine cannot enter
  `SENSOR-ON` until the display pipeline confirms a rendered frame carrying the visible red on-screen `CAM ON` privacy
  indicator (`media-on-indicator-presented`) matching the active `indicator-frame-gen` and fitting inside the viewport.
- **Trusted Shutter and Gallery:** Capturing a still requires a monotonic trusted touch token (`media-on-touch-in` +
  shutter release), storing captured frames into an 8-slot on-screen gallery with thumbnail previews and scrubbing
  previews immediately on lock or quarantine.

## Related Tests and Modules

- Source: [apps/browser.aln](../apps/browser.aln), [apps/comms.aln](../apps/comms.aln),
  [core/comms_store.aln](../core/comms_store.aln), [apps/media.aln](../apps/media.aln),
  [core/net_policy.aln](../core/net_policy.aln)
- Tests: [tests/test_browser.aln](../tests/test_browser.aln),
  [tests/workers/test_browser_v1_surface.aln](../tests/workers/test_browser_v1_surface.aln),
  [tests/test_comms.aln](../tests/test_comms.aln),
  [tests/test_media.aln](../tests/test_media.aln)
