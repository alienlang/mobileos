# Android APK Transpilation (AlienDroid-Lite)

MobileOS does not run an Android runtime (see `docs/ARCHITECTURE.md` Section 1). Instead, AlienDroid-Lite is an optional
host-side ahead-of-time (AOT) transpilation prototype that lifts pure-DEX Android APKs into native `--caps none` Pure
Alien MobileOS apps targeting `core/app_surface` v1 and `core/authority` without ART, Zygote, Binder, SurfaceFlinger,
Skia, or a Linux compatibility container.

## Architecture Pipeline

1. **APK Container Extraction (`core/apk_dex.aln`):** Validates PKZIP archives via upstream `zip_checked` (CVE-2018-1002200
   Zip-Slip, CVE-2017-13156 Janus gap, overlapping LFH, encrypted entry, CD/LFH cross-check, and zip-bomb ratio checks) and
   extracts STORED (method 0) and DEFLATE (method 8, via upstream `deflate`) entries with IEEE CRC-32 verification,
   strict `/` path-segment checks, duplicate-entry rejection, multi-DEX (`classes2.dex`) fail-closed rejection, aggregate
   uncompressed byte caps, and fail-closed refusal of any JNI native library (`*.so` or `lib/` path segment).
2. **Android Binary XML (AXML) Parser (`core/apk_dex.aln`):** Parses UTF-8 and UTF-16LE AXML string pools with owning-chunk
   bounds, NUL-termination, per-string and aggregate pool byte caps, element-nesting validation, and printable ASCII
   normalization. Extracts `AndroidManifest.xml` (validating third-party reverse-DNS package IDs, selecting the unique
   Activity carrying an `<intent-filter>` with both `android.intent.action.MAIN` and `android.intent.category.LAUNCHER`,
   and mapping `uses-permission`, `uses-permission-sdk-23`, and `uses-permission-sdk-m` fail-closed onto `core/authority`
   capability IDs) and `res/layout/activity_main.xml` widget trees.
3. **Dalvik DEX v035/v039 Parser and Verifier (`core/apk_dex.aln`):** Verifies magic, `endian_tag == 0x12345678`,
   non-overlapping 4-byte-aligned tables (`string_ids`, `type_ids`, `proto_ids`, `field_ids`, `method_ids`, `class_defs`),
   Adler-32 checksum via upstream `deflate_inf`, 32-bit ULEB128 via upstream `binfmt_wire`, NUL-terminated MUTF-8 strings
   under aggregate byte caps, enclosing-class method ownership, unique method names per class, strictly increasing method
   indices, zero `try/catch` (`tries_size == 0`), register/pool/branch bounds, no fall-off-end control flow, exact
   class/method/prototype/arity shim resolution (refusing unresolved calls fail-closed), and global method/instruction caps.
4. **AOT Pure-Alien Emitter (`core/apk_dex.aln`, `hal/linux/apk_transpile.aln`):** Bounds CLI file reads to 4 MiB + 1 byte
   with `O_NOFOLLOW`, validates the output module name, emits no untrusted metadata into comments, enforces a 512 KiB
   emitted-source ceiling, and generates a standalone `--caps none` Alien module (native and Wasm32 `--lib`, zero imports)
   with exact signed 32-bit Dalvik arithmetic, truncating division/remainder, atomic rollback on `ERR:DIV0` / `ERR:FUEL`
   (4096-step fuel cap), live `core/authority` grant checks bound to a host-supplied third-party app identity, and
   `core/app_surface` v1 framing.
5. **Mini-Android Shim Runner (`apps/apk_runner.aln`):** Pure `--caps none` runtime executing parsed `ApkBundle` structs
   with bit-exact `core/app_surface` v1 RGBA parity against AOT-emitted modules and live `core/authority` checks bound to
   a host-supplied third-party app identity on every public entry point (never the APK's self-asserted manifest package name).

## Accepted ZIP Profile, Security Boundaries, and Prototype Scope

- **Accepted ZIP profile (no APK Signing Block v2/v3 gap):** `zip_checked` enforces strict contiguous PKZIP framing (STORED
  method 0 or DEFLATE method 8, no ZIP64, no data descriptors, no preamble, no encryption, and no inter-LFH or LFH-to-CD
  gaps for CVE-2017-13156 Janus defense). APKs carrying an APK Signing Block v2/v3 between the last local file entry and
  the Central Directory are refused fail-closed (`rc=-4`); verify signatures externally and pass a plain re-zipped or
  unsigned PKZIP archive to Step 1.
- **No in-transpiler APK signature verification yet:** Step 1 never uses the manifest's self-asserted package name as a
  `core/authority` principal; callers must pass a host-verified third-party app ID (rejected if it matches reserved
  `app.*`, `sys.*`, or `launcher` identities).
- **Hard refusals (fail-closed):** JNI native libraries (`*.so`), multi-DEX (`classes2.dex`), `try/catch` handlers
  (`tries_size > 0`), unresolved method calls, ambiguous/missing `MAIN`+`LAUNCHER` Activity, unmapped Android permissions,
  non-ASCII/control strings, and runtime reflection / dynamic class loading.
- **Unwired shell integration:** Step 1 delivers the verified transpiler, host CLI (`hal/linux/apk_transpile.aln`), runner
  (`apps/apk_runner.aln`), and end-to-end test suite (`tests/apk/test_apk_transpiler.aln`). Launcher/App Store install
  wiring and broader Android/Compose widget coverage follow in Steps 2 and 3.

## Usage

```sh
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  hal/linux/apk_transpile.aln path/to/app.apk out/transpiled_app.aln apps.transpiled_app
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_transpiler.aln
```
