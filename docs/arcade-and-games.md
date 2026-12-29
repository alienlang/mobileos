# Alien Arcade: Pure-Alien 2D HDR and 3D Mobile Games

AlienMobile OS ships **Alien Arcade** (`apps/arcade.aln` + `apps/arcade_gfx.aln`), a pure `--caps none` mobile game
hub wired directly into the live `hal/web/` Wasm32 preview (`VIEW-ARCADE`) with zero host imports and zero vendored
libraries.

<p>
  <img alt="AlienMobile OS Arcade running Plasma Rift 2D HDR and Hyperion 3D live in the phone bezel" src="assets/mobileos-games-showcase.gif" width="360">
</p>

## Try It Live

Launch [https://alienlang.github.io/mobileos/](https://alienlang.github.io/mobileos/), unlock with demo PIN `1234`, and
tap the neon **ALIEN ARCADE** banner at the bottom of Home. Drag anywhere on the screen to steer (or use `A`/`D`,
`Space` for turbo boost, and `G` to switch games).

## Built on Upstream `alienlang/alien` Game Libraries

MobileOS imports upstream game engine and 3D math modules directly from `$ALIEN_HOME/lib/game/` at `ALIEN_REV` without
copying any upstream library files:

- `game.core`: deterministic fixed-point and trig helpers
- `game.draw`: AGDL v1 binary draw-list encoder (`agdl-world-theme`, `agdl-starfield`, `agdl-ring-glow`, `agdl-circle`,
  `agdl-line`, `agdl-tri`)
- `game.math3d`: 3D perspective camera projection, shaded megastructure boxes (`m3-emit-box`), rotating octagonal warp
  gates (`m3-emit-octa-gate`), 3D starfighter mesh (`m3-emit-starfighter`), thruster ribbons
  (`m3-emit-thruster-ribbons`), floor shadows (`m3-emit-floor-shadow`), and 3D particle bursts
  (`m3-emit-particle-burst`)

## Games Included

- **Plasma Rift 2D (HDR Aurora Shooter):** Multi-layer cyan and magenta aurora sine waves, parallax starfield,
  rotating faceted teal/cyan crystal drones with radial additive bioluminescent halos, orbital boss rift rings,
  twin-thruster delta starfighter, plasma bolt hits with combo scoring, hazard shield damage and wave reset, and
  shockwave bursts.
- **Hyperion 3D (Megastructure Trench Runner):** Full 3D perspective neon floor grid, left cyan-teal and right
  violet-magenta shaded monolith towers, rotating glowing octagonal warp gates, banking 3D starfighter with floor
  shadow and turbo thruster plumes, and horizon nebula planet.

Both games advance on a cadence-independent 16 ms fixed-step accumulator driven by trusted monotonic time (`now-ms`),
start at score `0` and full `100` shield, expose accessibility nodes for every Hub and HUD button, and position the
HUD dynamically above the navigation bar on short and tall viewports alike (`360 x 600` through `360 x 900+`).

## Software HDR Rasterizer and OS Security Boundaries

- `apps/arcade_gfx.aln` rasterizes AGDL v1 binary draw-lists directly into the MobileOS RGBA buffer with alpha and
  additive HDR bloom blending and full destination-span bounds checking.
- On Wasm32 at `360 x 800`, full Arcade frame render times measure around `3.6-4.4 ms` p99 (well inside the `16.67 ms`
  60 Hz budget, alongside `1.6 ms` p99 for standard shell views).
- Even during 60 fps gameplay, the trusted system status strip (`y = 0..36`), bottom navigation bar (`HOME`/`LOCK`),
  swipe-up Home gesture, left-edge swipe-back gesture, and capability consent prompts remain owned and composited by
  `core/shell.aln` above the game surface.

## Related Source and Tests

- Source: [apps/arcade.aln](../apps/arcade.aln), [apps/arcade_gfx.aln](../apps/arcade_gfx.aln),
  [core/shell.aln](../core/shell.aln), [hal/web/wasm_entry.aln](../hal/web/wasm_entry.aln)
- Tests: [tests/ui/test_arcade.aln](../tests/ui/test_arcade.aln)
