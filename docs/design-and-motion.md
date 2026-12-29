# Alien Design System, Transitions and Interactive Gestures

AlienMobile OS uses the **Alien Obsidian and Bioluminescent Teal** visual language (`core/theme.aln`) paired with a
deterministic fixed-point integer motion and gesture engine (`core/motion.aln`). Every color token, easing curve, and
gesture overlay compiles with `--caps none` and renders bit-identically on native x86-64 and zero-import Wasm32 across
the tested shell parity traces (shell P1 views `<= 1.7 ms` p99 native/Wasm32 with `steadyGrowth = 0 B`; HDR Arcade views
run separately at `~3.6-4.4 ms` p99 Wasm32 at `360 x 800`).

<p>
  <img alt="AlienMobile OS transitions, wrong-PIN shake, swipe gestures, Quick Settings shade, and dwell prompt animation" src="assets/mobileos-gestures-transitions.gif" width="360">
</p>

## Alien Obsidian Visual Language (`core/theme.aln`)

- **Color Palette:** Deep Obsidian canvas (`#050814`) topped by a multi-band bioluminescent teal aurora zenith,
  pre-composited opaque elevated glass cards (`#0E1629` and `#131E36`) with top specular catch-lights and crisp 1-2 px
  rim borders, Alien Teal brand accents (`#99F6E4` / `#5EEAD4` / `#2DD4BF` / `#0F766E`), and semantic app accents
  (Clock cyan `#38BDF8`, Calc emerald `#34D399`, Notes amber `#FBBF24`, Settings violet `#A78BFA`, Arcade neon
  magenta-cyan `#E879F9` / `#22D3EE`, Lock/Deny rose `#881337`).
- **Alien Capability Shield Emblem:** Procedural split-parentheses smartphone and shield emblem on the Lock Screen
  matching [docs/assets/mobileos-logo-dark.svg](assets/mobileos-logo-dark.svg).
- **Security and Test Pixel Contracts:** Preserves exact `#090D1A` at `(0, nav-y)`, `#181E2A` at `(0, ime-panel-top)`,
  `0xFF202020` across the Notes attachment mask, and 100% opaque prompt cards (zero app bleed-through under gate P7).

## Deterministic Fixed-Point Motion and Gestures (`core/motion.aln`)

All easing curves run on `0..1024` integer fixed-point progress over trusted monotonic millisecond timestamps (zero
floats, bit-exact native vs Wasm32 parity):

- **Lock to Home Unlock Slide (`160 ms`, `ease-out-cubic`):** Reveals the Home launcher smoothly on 60 Hz animating
  hosts right after the scanout-attested neutral handoff latches, while staying settled (`0 px` offset) on non-ticking
  and coarse-clock HAL hosts so cross-HAL frame parity holds identically.
- **Home to App Slide (`220 ms`) and App to Home Return (`220 ms`):** Smooth vertical cubic ease-out slide on app open
  and dismissal.
- **Wrong-PIN Damped Shake (`320 ms`):** Piecewise damped horizontal oscillation (`+/- 10 px`) with coral-rose dot
  alert halos on invalid PIN entry.
- **Interactive Left-Edge Swipe-Back:** Dragging right from the left margin (`x <= 16`) slides out a glowing Alien Teal
  `<` chevron pill and peeks standard shell apps right (`dx / 4`); releasing past `dx >= 64 px` commits Home.
- **Interactive Bottom Pill Swipe-Up:** Dragging upward from the bottom gesture pill (`y >= viewport_h - 24`) lifts
  standard shell apps smoothly (`dy / 3`) and stretches the glowing teal gesture bar; releasing past `dy <= -52 px`
  commits Home.
- **Quick Status Shade Pull-Down:** Dragging down from the open area of the status strip pulls down the frosted
  obsidian Quick Status overlay (`EPOCH` and `GRANTS` readout tiles) over dimmed background surfaces.
- **Permission Prompt 500 ms Dwell Countdown Bar:** Keeps every pixel inside the attested consent card (`DENY`,
  `ALLOW`, and card frame) 100% static across the entire dwell window, while rendering a 5 px Alien Teal dwell progress
  bar outside (below) the card for `0 < dwell_ms < 500`.
- **On-Demand 60 fps Web Host Loop (`hal/web/app.mjs`):** Runs `requestAnimationFrame` only while `wasm.anim_active()`
  reports an active transition, outside dwell countdown, gesture, or Arcade game, falling back to the standard 1 Hz
  clock timer when settled.

## Related Source and Tests

- Source: [core/theme.aln](../core/theme.aln), [core/motion.aln](../core/motion.aln),
  [core/shell.aln](../core/shell.aln), [hal/web/wasm_entry.aln](../hal/web/wasm_entry.aln),
  [hal/web/app.mjs](../hal/web/app.mjs), [hal/web/style.css](../hal/web/style.css)
- Tests: [tests/ui/test_theme_motion.aln](../tests/ui/test_theme_motion.aln),
  [tests/test_p1_frame_cost.aln](../tests/test_p1_frame_cost.aln),
  [tests/test_wasm_parity.aln](../tests/test_wasm_parity.aln)
