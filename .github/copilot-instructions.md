# Repository Rules for alienlang/mobileos

Follow [`AGENTS.md`](../AGENTS.md) and [`docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md) for all changes in this
repository.

## Non-negotiable architectural boundaries

- **Reference, never copy upstream `alienlang/alien` libraries:** Always import upstream modules (`browser.*`, `os.*`,
  `html5`, `doc.markdown`, `crypto*`, and libraries under `lib/browser/*`, `lib/os/*`, `lib/media_*.aln`, `lib/db_mobile/*`, `lib/ml_mobile/*`,
  `lib/touch/*`) directly via `--lib-dir "$ALIEN_HOME/lib"` and consume upstream improvements by moving `ALIEN_REV`
  forward once merged upstream. Never copy, vendor, fork, or reimplement upstream `alienlang/alien` libraries in
  `alienlang/mobileos`.
- **Upstream general, UI-free OS capabilities to `alienlang/alien`:** Any general OS capability that is not
  mobile-specific MUST be built and upstreamed in `alienlang/alien` under `lib/os/` (using nested subdirectories as
  needed to comply with the `<= 50` files-per-dir rule) as a UI-free headless library so AlienOS Desktop and other
  form factors reuse it without duplicating code. Pre-existing general modules in `core/` are
  tracked for upstream migration and are not precedent for new general OS libraries here.
- **Keep `alienlang/mobileos` mobile-specific:** Restrict this repository to mobile UI/UX views (`apps/*.aln`), mobile
  shell and touch composition, and mobile HAL bindings (`core/amhal.aln`, `hal/`).
- **Pure Alien and hygiene gates:** Use `.aln` (`--caps none`) for `core/` and `apps/`, `.als` only in `hal/`, plain
  ASCII prose (no em/en dashes, no Markdown/HTML tables), and verify `make check ALIEN_HOME=/path/to/alien` with zero
  violations before pushing.
