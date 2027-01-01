# Android APK Transpilation (AlienDroid-Lite)

MobileOS does not run an Android runtime (see `docs/ARCHITECTURE.md` Section 1). Instead, AlienDroid-Lite is an optional
host-side ahead-of-time (AOT) transpilation and sandboxed execution pipeline that lifts pure-DEX Android APKs into native
`--caps none` Pure Alien MobileOS apps targeting `core/app_surface` v1, `core/authority`, `core/vfs`, and `core/net_policy`
without ART, Zygote, Binder, SurfaceFlinger, Skia, or a Linux compatibility container.

## Architecture Pipeline

1. **APK Signature Scheme v2/v3 Verification and Safe Stripping (`core/apk_signature.aln`):** Verifies Android APK
   Signature Scheme v2 (`0x7109871a`) and v3 (`0xf05368c0`) Signing Blocks (`"APK Sig Block 42"`) fail-closed using
   upstream `crypto`, `x509`, and `x509_crypto` (`--caps none`, Wasm32 imports=0). Enforces exact EOCD framing (no ZIP
   comment or trailing bytes), matching top/bottom block sizes, strict block pair allowlist (`v2`, `v3`, and at most one
   all-zero Android 4 KiB alignment padding block `0x42726577`, rejecting duplicates and unknown IDs), AOSP `apksigner`
   optional 4-byte zero-length v2 `signed_data` tail, strong SHA-256/SHA-512 signature allowlist (ECDSA P-256/P-384/P-521,
   RSA-PSS >=2048-bit with RFC 4055 SPKI parameter verification treating `saltLength` as the minimum allowed salt while
   enforcing the APK algorithm's exact 32-byte or 64-byte salt, RSA-PKCS1v15 >=2048-bit), exact ordered algorithm-ID
   parity between `signatures` and `signed_data.digests`, leaf and extra X.509 DER parsing with constant-time SPKI binding,
   Android v2-to-v3 stripping-protection attribute (`0xbeeff00d`) enforcement, fail-closed rejection of unsupported v3
   proof-of-rotation attributes (`0x3ba06f8c`), disjoint valid v3 SDK ranges `[1..2147483647]` covering target SDK 34,
   1 MiB chunked whole-APK SHA-256/SHA-512 digest verification, and order-independent caller-supplied certificate SHA-256
   pin matching (`apk-verify-v2-v3-pinned`, requiring every verified signer to match the trusted pin set and preserving
   the complete `signer-cert-sha256s` vector on `ApkBundle`). After verification, produces a gap-free contiguous PKZIP
   archive ready for `zip_checked`.
2. **APK Container Extraction (`core/apk_dex.aln`):** Validates contiguous PKZIP archives via upstream `zip_checked`
   (CVE-2018-1002200 Zip-Slip, CVE-2017-13156 Janus gap, overlapping LFH, encrypted entry, CD/LFH cross-check, and
   zip-bomb ratio checks) and extracts STORED (method 0) and DEFLATE (method 8, via upstream `deflate`) entries with IEEE
   CRC-32 verification, strict `/` path-segment checks, duplicate-entry rejection, multi-DEX (`classes2.dex`) fail-closed
   rejection, aggregate uncompressed byte caps, and fail-closed refusal of any JNI native library (`*.so` or `lib/` path
   segment).
3. **Android Binary XML (AXML) Parser (`core/apk_dex.aln`):** Parses UTF-8 and UTF-16LE AXML string pools with owning-chunk
   bounds, NUL-termination, per-string and aggregate pool byte caps, element-nesting validation, and printable ASCII
   normalization. Extracts `AndroidManifest.xml` (validating third-party reverse-DNS package IDs, selecting the unique
   Activity carrying an `<intent-filter>` with both `android.intent.action.MAIN` and `android.intent.category.LAUNCHER`,
   and mapping `uses-permission`, `uses-permission-sdk-23`, and `uses-permission-sdk-m` fail-closed onto `core/authority`
   capability IDs) and the one layout the resource table names. A vertical tree may hold `TextView`, `Button`,
   `EditText` with hint/focus/text input, horizontal rows, a verified custom `View`, `ScrollView`, and `RecyclerView` /
   `androidx.recyclerview.widget.RecyclerView` rendering up to 4 visible rows; deeper nesting and several layouts refuse.
4. **Dalvik DEX v035/v039 Parser and Verifier (`core/apk_dex.aln`):** Verifies magic, `endian_tag == 0x12345678`,
   non-overlapping 4-byte-aligned tables (`string_ids`, `type_ids`, `proto_ids`, `field_ids`, `method_ids`, `class_defs`),
   Adler-32 checksum via upstream `deflate_inf`, 32-bit ULEB128 via upstream `binfmt_wire`, NUL-terminated MUTF-8 strings
   under aggregate byte caps, flat class hierarchy (refusing user-class superclass inheritance fail-closed so virtual
   overrides cannot be mis-dispatched), `class_data_item` declared instance fields and field type descriptors (`I` vs
   reference), enclosing-class method ownership, unique method names per class, strictly increasing field/method indices,
   zero `try/catch` (`tries_size == 0`), exact `ins`/prototype parameter-count parity, lifecycle/click handler
   signatures in both the real shapes (`onCreate(Bundle)`, a layout click handler taking the `View`) and the synthetic
   `()V` shape, return-type opcode parity, strict `move-result`/`move-result-object`
   adjacency AND control-flow enforcement (refusing any branch target landing on `move-result*`), register/pool/branch
   bounds, no fall-off-end control flow, bounded per-class field slots (`<= 16`), defined-class `new-instance`, typed `new-array` and exact `fill-array-data` verification, exact `Lorg/alien/Shim;` descriptor resolution, exact
   `(class, name, proto)` intra-APK multi-method call resolution (checking static/direct/virtual dispatch kind and exact
   parameter arity), and global method/instruction caps.
5. **Shared Pure Runtime Engine and Capability Bridges (`core/apk_bridge.aln`):** Pure `--caps none` (Wasm32 imports=0)
   engine shared by both `apps/apk_runner.aln` and AOT-transpiled modules emitted by `core/apk_aot.aln`:
   - Typed VM register and field values (`VK-INT`, `VK-STR`, `VK-OBJ`, `VK-ARR`, `VK-NULL`, `VK-LAUNCHER`) with
     true Dalvik reference equality (`apk-val-eq?`, `apk-val-is-zero?`, interned DEX `const-string` literals vs unique
     runtime string object IDs), nullable `String[]` elements, runtime array length/index, declared field-type, and
     Shim argument-kind enforcement (`ERR:TYPE`), null/invalid handle refusal (`ERR:NPE`), bounds checks (`ERR:AIOOB`,
     `ERR:NEG-ARRAY`), allocation ceilings (`ERR:OOM`), 136-byte text limit matching `core/app_surface`, deterministic
     event-boundary heap GC reclaiming unreachable transient objects/arrays, and identical intra-APK call depth capping
     (`MAX-CALL-DEPTH = 384`, `ERR:STACK`) over 131,072 event steps and a separate 65,536-step draw budget (`ERR:FUEL`) in both Runner and AOT. That depth needs a real stack behind it, and the two Wasm builds don't get there the same way, because only one of them is the browser product. The preview runner stores every suspended Dalvik caller on the heap, including a return that still owes a `StringBuilder` append or the custom constructors after `setContentView`, and one self-tail loop drives each instruction. Its host depth therefore doesn't follow app call depth, so the Makefile keeps the portable `-O2 --wasm-no-eh --wasm-no-tail-call --wasm-stack-size 8192` flags and the preview doesn't need a browser to support Wasm tail calls. The 8192 KiB there is the Wasm shadow stack, not room for 384 host calls. Emitted code used to give every method one host function, which meant that `-O2` fixed large arithmetic methods but a recursive method with forty real framework calls still exhausted Node's host stack. The emitter now gives a shared tail-recursive runner eight instructions per chunk and splits every dispatcher into eight-case links, so method and app size no longer decide a frame. A chunk loops over its own instructions and hands control back only when it leaves them, because returning a step for every instruction turned out to be where most of the cost lived. Transpiled Wasm isn't the preview, though, and it still needs `-O2 --wasm-no-eh --wasm-stack-size 8192` on a host with tail calls; you shouldn't pass `--wasm-no-tail-call`, because the fixed chain from a chunk through dispatch to the next method otherwise stays on the host stack at all 384 levels. A browser without tail-call support may refuse to validate such a module at all, so don't ship one there and run the APK in the runner instead. The tests pin the runner to a 256 KiB Node host stack, about a quarter of the default, while it recurses to the cap through a draw, 240 add-int instructions, 160 real `setText` calls, 62 nested `setContentView` calls ending in `sb.append(this)`, a plain append, a listener, and the same nested APK through a store launch. A deep version that returns cleanly runs in that row too, since an error on its own wouldn't prove the suspended frames resume. The transpiled row pins the 984 KiB default, so `ERR:STACK` has to answer before either stack can trap. The bound isn't free, but it doesn't cost what the first version of it did. Interleaved Node runs of the recorded eight-move Open Flood game, medians over repeated rounds on one pinned core, put a visible runner tap (`apk_tap` plus its render) at 10.10 ms before heap callers, 11.03 ms while fields and arithmetic also returned a machine for the loop to resume, and 10.12 ms now that only an invoke can suspend a caller. That's within the noise of the old runner. The same game transpiled took 73.5 ms as whole methods, 91.0 ms while a chunk returned after every instruction, and 74.5 ms with chunks that loop. A target the verifier has already resolved now calls its method directly at the same depth plus one, while an out-of-range target keeps the dispatcher and its `ERR:UNRESOLVED`. Timing hasn't settled a gain in either direction, though. One interleaved set of Node runs leaned slightly toward direct calls, while four later timing variants put direct calls 0.57% to 0.88% slower than chunked dispatch. These measurements were noisy and unpinned, since the container didn't apply the requested CPU affinity, so the honest reading is parity within the noise rather than a gain. A visible tap in the transpiled game takes roughly 9 ms. The cost can't grow with game state, because the event and draw fuel are fixed and the board stays at 324 cells on every move. Size is the larger bill: the runner module grows from 1.45 MB to 1.47 MB, while the transpiled game grows from 1.12 MB to 1.62 MB because every chunk and dispatch link is its own function. No fuel, depth or surface budget moved to make any of that look smaller.
   - `SharedPreferences` (`prefGetInt`, `prefPutInt`, `prefGetString`, `prefPutString`) routed through `core/vfs` checked
     third-party preference APIs (`vfs-third-party-pref-read`, `vfs-third-party-pref-write`) under isolated per-package
     paths `/apps/pkg_<32hex>/prefs.kv` (reserving `app.pkg_*` across `vfs-app-id-valid?`, `vfs-cap-valid?`, all
     capability minters, `vfs-cap-auth-check`, and `vfs-cap-allows-path?` so built-in apps can never claim third-party
     roots). Enforces parent directories, read-only node protection, per-app 64 KiB and global 4 MiB quotas, canonical
     `vfs-tree-digest` updates compatible with `hal/linux/store_persist.aln` (`store-encode` / `store-decode`), lossless
     `=`/`\` value encoding, live `core/authority` lock/quarantine/revocation/foreground checks, and monotonic
     `VfsAuthRecord` replay-floor latching even on denied calls (`ERR:VFS-DENIED`).
   - `HttpURLConnection` (`httpGet`, `httpPost`) enforcing strict `https://` public DNS hostnames (refusing plaintext
     `http://`, userinfo, raw IP literals including public IP literals, localhost, `.local`, and request bodies >512B),
     `#fragment` stripping, `?query` normalization, host-supplied DNS resolution (configurable before `onCreate` via
     `apk-app-init-full` / `app-init-full` or dynamically via `apk-app-with-dns` / `app-with-dns`) vetting every resolved
     IP via `core/net_policy` `net-ip-public?` (refusing unresolved or any private/loopback/metadata IP fail-closed),
     recording the principal `app-id`, vetted `resolved-ip`, and exact authorization epochs (`barrier-gen`,
     `session-epoch`, `focus-epoch`) in `ApkHttpReq`, live `core/authority` `CAP-NETWORK` grants intersected with the
     manifest capability mask, `net-commit-with-auth` admission plus `net-charge-conn` response byte quota charging,
     monotonic retention of updated `NetPolicyState` fences and `AuthorityState` (`LIFE-ONCE` grant consumption) across
     both success and denial, monotonic host radio/airplane-mode syncing (`apk-sync-net-policy`), and
     live-authority-gated request-log draining (`apk-drain-net-log` discards staged requests on revocation, lock,
     background/refocus epoch change, quarantine, route loss, or airplane mode).
   - Shared viewport-clamped hit-testing (ignoring undrawn RecyclerView rows/padding), live authority lock/foreground
     gating on ALL interactive UI inputs (button/row touch handlers, focus, text, and scroll) with unconditional
     retention of incoming `AuthorityState` on every event branch, and `core/app_surface` v1 RGBA rendering with title bar
     drawn on top of scrolled widgets.
6. **AOT Emitter and Mini-Android Shim Runner (`core/apk_aot.aln`, `apps/apk_runner.aln`, `hal/linux/apk_transpile.aln`):**
   `hal/linux/apk_transpile.aln` validates CLI flags fail-closed (rejecting any unknown `-*`/`--*` flag before `--` and
   extra positional arguments), bounds file reads to 4 MiB + 1 byte with `NOFOLLOW | NONBLOCK | REGONLY`, auto-verifies
   v2/v3 APK Signing Blocks whenever present, supports `--require-signed` and `--pin-cert-sha256 <hex64>` (printing all
   verified signer SHA-256 fingerprints and distinguishing pinned vs unpinned integrity verification), and emits
   standalone `--caps none` Pure Alien modules (native and Wasm32 `--lib`, zero imports) with bit-exact RGBA parity
   against `apps/apk_runner.aln`.

7. **Package Sandbox & App Store Integration (`core/pkg_sandbox.aln`, `apps/app_store.aln`):**
   - `core/pkg_sandbox.aln` detects PKZIP/APK payloads (`pkg-payload-is-apk?`, matching leading PKZIP headers and
     tail ZIP EOCD records so prefixed/polyglot/empty archives fail closed), automatically enforces pure-DEX
     verification, v2/v3 signature verification (when present, required, or pinned), strict third-party package ID
     validation (`vfs-valid-third-party-pkg?`, refusing `app.*`, `sys`, `sys.*`, `launcher`, `launcher.*`), and exact
     manifest-to-APK binding (`AndroidManifest.xml` package name and bijectively mapped permissions must match the
     signed MobileOS `PkgManifest.app-id` and `requested-caps` exactly) inside `pkg-install`, `pkg-install-hybrid`,
     `pkg-install-apk`, and `pkg-install-apk-hybrid`. MobileOS pins the publisher Ed25519/Hybrid key across upgrades
     in `PkgRegistry.gen-history`; callers enforcing Android X.509 certificate continuity across upgrades pass
     `pinned-cert-sha256s` to `pkg-install-apk` / `store-install-apk-*`.
   - `apps/app_store.aln` surfaces honest APK candidate verification labels (`SIG: APK V2/V3 VERIFIED`,
     `SIG: APK DEX VERIFIED`, `SIG: INVALID APK`, `SIG: APK MANIFEST MISMATCH`), installs verified pure-DEX APKs
     alongside native MobileOS apps with zero ambient capabilities (`granted-caps = 0`), and provides unified
     authority-gated launch (`store-launch-entry`, `store-launch-selected`, `store-launch-selected-apk` with strict
     APK-only enforcement, and `store-launch-app`) verifying exact catalog manifest fields (including signed
     `payload-sha256`) and publisher Ed25519 signature parity against the installed package before returning
     `LAUNCH-KIND-NATIVE` or `LAUNCH-KIND-APK` (using the signed `app-id` as the launched display title so an
     unsigned catalog title cannot spoof the launched identity; hybrid-installed APKs also require the publisher
     Ed25519 signature in `CatalogEntry.signature` to launch through `AppStoreState`).
   - Live sandbox dispatchers (`store-apk-on-touch`, `store-apk-on-text`, `store-apk-on-scroll`,
     `store-apk-sync-net-policy`, `store-apk-drain-net-log`, `store-apk-encode-surface-v1`) re-verify installation,
     exact `version-code`, exact `install-gen`, exact `payload-sha256`, active unrevoked signers, live `AuthorityState`
     lock/foreground state, exact package-sandbox network `(grant-id, cap-epoch)` binding (forwarding exact grant-id to
     `net-commit-with-exact-grant` so coexisting grants never override a registry-bound `LIFE-ONCE` grant), and signed
     package storage quota on `SharedPreferences` writes. Staged outbound requests are purged immediately on touch,
     text, scroll, sync, or drain whenever `CAP-NETWORK` is revoked or re-granted under a different grant/epoch, on
     full host `NetPolicyState` denials (airplane, metering, firewall, app removal, allowlist, shutdown), or on
     upgrade/uninstall/signer revocation. Hosts must thread the returned `LaunchedApp` and `AuthorityState` linearly
     (single-instance state threading) so consumed `LIFE-ONCE` grants and drained queues are never replayed from stale
     snapshots.

## Real Android Toolchain Output (Step 4)

Step 4 starts from evidence rather than from a guess about what `d8` emits. Its fixture is one offline counter and notes
app written in ordinary Java with zero `org.alien` imports, built with OpenJDK 1.8.0_514 `javac` and `keytool`, Android
build-tools r30.0.3 (`aapt2` 2.19-6966805, `d8` 2.1.7-r1, `apksigner` 0.9, `zipalign`) and the platform-30_r03
`android.jar` (API 30, minSdk 21). The downloads were `build-tools_r30.0.3-linux.zip` (sha256
`24593500aa95d2f99fb4f10658aae7e65cb519be6cd33fa164f15f27f3c4a2d6`) and `platform-30_r03.zip` (sha256
`f3f5b75744dbf6ee6ed3e8174a71e513bfee502d0bc3463ea97e517bff68d84e`). The build ran `aapt2 compile`, `aapt2 link` against
`android.jar`, `javac -source 8 -target 8`, `d8 --min-api 21`, `zipalign -f 4`, and `apksigner` with an RSA-2048 key so
the APK carries v1, v2 and v3 signatures. The result hashes to
`99c04d51675affb4196922a3ab50c8ad083c243cfffbc253cb4addd9ebb17fad`, its signer certificate to
`7236c260efb29b1faf5d06e8fb497a3be327e61ce9eac7b441682f5b67dfb970`, and its `classes.dex` to
`81e5969e64e39add96f21f32991c55c070656e876baaeee97e0c0fdd15075e7d`. `tests/apk/test_apk_real.aln` carries those bytes as
hex, so the gates stay Pure Alien with no JDK anywhere near CI.

Two limits of real toolchain output are worth stating before the format work:

- **EC certificates from `keytool` do not verify.** Java writes NULL AlgorithmIdentifier parameters where RFC 5758 says to
  omit them, and the upstream X.509 parser refuses that encoding. Cryptography belongs upstream, so MobileOS does not
  patch it here, and the fixture is RSA-2048 like most signed APKs.
- **`aapt2` alignment padding is not valid ZIP.** Both r30 and r34 write a whole local extra field of a few zero bytes to
  align a stored `resources.arsc`, and upstream `zip_checked` rightly refuses it as malformed TLV. `apksigner` also leaves
  an all-zero gap of under 4 KiB before the signing block it aligns, which stripping alone would keep. Every real APK with
  resources hits at least the first of these.

The fix sits in the signing-block stripper, because that code runs after every signer has verified and before anything hands
bytes to `zip_checked`. It rebuilds an archive only when the local entries tile their span exactly in central-directory
order, when each local header agrees with its directory record on flags, method, CRC, sizes and name, and when the only
padding present is a 1 to 3 byte all-zero local extra field or that bounded zero gap. Entry data and every other header byte
stay exact, and only extra lengths and offsets move. Anything else comes back untouched, including a gap between entries,
an overlapping offset, a data descriptor or a ZIP64 sentinel, because accepting or refusing an archive stays with
`zip_checked`, which always validates the result in full. Unsigned APKs get no canonicalization, since the rewrite is only
allowed on bytes a signature has already covered.

On top of that container, `core/apk_resources.aln` reads the minimal `resources.arsc` a layout needs: one package in the
default configuration, the global, type and key string pools, and `id`, `layout` and `string` entries under the same caps
and owning-chunk checks as binary XML. Numeric view IDs such as `@0x7f010000` and `@string` text or hints now resolve
through that table, whose package must match the manifest and whose one layout entry must name the layout being drawn.
Themes and styles, drawables, densities, locales, styled strings and complex values stay refused, and a layout tag the
renderer does not draw is now a refusal rather than a widget that quietly disappears.

`hal/linux/apk_transpile.aln --report-compat <input.apk>` is the read-only reporter that bounds the rest of the step. It
verifies a signing block when one is present and never scans bytes whose signature failed, while a plainly unsigned APK is scanned as it stands, then counts every unsupported opcode, method, field and resource type in
a well-formed DEX instead of stopping at the first refusal, asking `core/apk_dex.aln` what the verified subset supports.
An APK that fails much earlier gets an honest stage line rather than an invented inventory, and the report always ends with
the full verified parse, which remains the only verdict that matters. On the fixture, the report named four opcodes
(`check-cast`, `const/high16`, `invoke-interface`, `invoke-super`), 22 methods, no unsupported fields, a five-register
synthetic listener constructor, and `new-instance` of `StringBuilder`. The runtime below answers exactly that inventory, and
the same report on the same bytes now ends with `result: statically compatible (launch can still refuse)`. That wording
matters, because a static parse cannot know that a layout ID chosen at run time exists. The scanner also has global budgets over encoded entries, method bodies, code units, distinct findings, finding-key bytes and decoded prototype bytes. It charges repeated spans, sorts by merging, and says when a cap truncated the report, so shared class data or thousands of distinct methods cannot turn a small APK into hours of work or an enormous report.

Native entries get the same treatment, but only after a signature verifies. The diagnostic container path applies the
archive, ratio, total-size, CRC and DEFLATE checks to `.so` and `lib/` entries, discards their payloads, and keeps names
and sizes for at most 32 rows before saying the inventory was truncated. It doesn't parse ELF, and unsigned or tampered
bytes don't receive an inventory at all. The report says plainly that JNI doesn't run, while the full verified parse and
every installer path still refuse the app.

### The object model and framework surface

`core/apk_framework.aln` owns the class facts casts and dispatch consult, plus the exact allowlist that turns a call into a
bridge symbol. Every entry pins the class, name, prototype and invoke kind together, so rewriting an `invoke-interface` on
`SharedPreferences` to a virtual call fails verification rather than finding a nearby meaning. The key preserves the owner, name, prototype
and invoke kind through dispatch, so the bridge can require a live receiver that's assignable to the declared owner.
Virtual calls then dispatch on the receiver's runtime class: an APK override of `toString`, `equals`, `hashCode` or an
Activity method wins even through an Activity reference, while `invoke-super` reaches `Activity.onCreate`, the one super call ordinary Java in this subset needs; `super.setContentView` and other super methods stay refused. The verifier validates super calls against the caller's superclass and interface calls against an actual interface,
and the reporter uses the same rules.

Handles carry class tags, and bridge-owned objects carry ownership too. Defined classes in the `android.`, `androidx.`,
`java.`, `javax.` and `org.alien.` namespaces are refused, while views, editables, preferences and editors still require
a bridge-owned handle at run time, so neither layer has to trust a class string alone. The verified launcher constructor
runs before `onCreate`, because field initializers live there. Other constructors are ordinary direct instance void methods, while `<clinit>` stays refused because nothing
here runs static initializers, and claiming otherwise would silently drop them. The decoder accepts `check-cast` (null
passes, as Dalvik requires), `const/high16`, `invoke-super`, `invoke-interface`, and five invoke registers, since the
synthetic listener constructor `d8` generates needs all five. Synthetic accessors such as the one incrementing the outer
counter need no special case at all. Capturing lambdas work through the same synthetic class, while a lambda that captures nothing is refused because `d8` gives it a static initializer and a static `INSTANCE` field, and this subset has neither. A private nested helper can also make `d8` generate a second constructor, which the overload restriction refuses.

Interface dispatch is deliberately narrow. The verifier requires every defined `View.OnClickListener` implementation to
carry a virtual `onClick(View)`, and both the runner and emitter dispatch by the receiver's runtime class, without opening
general user inheritance, which the flat superclass rule still refuses.

The mapped surface covers `Activity.onCreate(Bundle)` with a null Bundle, `setContentView(int)`, `findViewById`, the
`View`, `TextView`, `Button` and `EditText` family, `getSharedPreferences` with its `Editor`, and a small `java.lang` core
(`Object`, `String`, `StringBuilder`, `Integer`, `Math`). Semantics that are easy to get subtly wrong behave the Android
way, and the suite checks each one:

- `findViewById` on an unknown ID, or before a content view exists, returns null, so the later call is the NPE. A wrong
  layout ID in `setContentView` is an error instead, and taps don't reach a screen that was never installed.
- `EditText.getText` returns a live `Editable` buffer. Typing mutates the current buffer, `setText` installs a fresh one,
  and a retained older buffer keeps its own text across replacement and `setContentView`.
- `Editor` writes buffer until `apply` or `commit`, then land as one checked VFS write. Differently named preference
  files namespace their keys inside the same per-package store, so a name adds no authority and shares no keys. Preference
  names are 1 to 32 identifier bytes and keys are 1 to 64, while one editor may buffer at most 64 combined puts and
  removals in 8 KiB of encoded state.
- Listeners fire on TextView, Button and EditText alike. An EditText takes focus first and then clicks, as Android does.
- `setText(int)` and `setHint(int)` resolve through the verified resource strings. A resource the table doesn't carry is
  an error, and text keeps the 136-byte surface limit.

`org.alien.Shim` still works for the Step 2 and Step 3 suites, but it's deprecated: new fixtures should use the real
framework names, and the Shim keeps no authority the framework mapping couldn't use anyway. Nothing in this layer reaches
past the existing bridges, since preferences go through the same checked third-party VFS APIs, taps and typing keep the
live authority checks, and no framework call touches the network.

### Reproducing the fixture

The Java is short enough to record in full, which beats describing it and hoping the description rebuilds the same shapes:

```java
package com.example.counter;

import android.app.Activity;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;

public class MainActivity extends Activity {
    private int counter;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);
        final TextView count = (TextView) findViewById(R.id.count);
        Button increment = (Button) findViewById(R.id.increment);
        final EditText note = (EditText) findViewById(R.id.note);
        final SharedPreferences prefs = getSharedPreferences("counter", MODE_PRIVATE);
        counter = prefs.getInt("count", 0);
        count.setText("Count: " + counter);
        note.setText(prefs.getString("note", ""));
        increment.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                counter++;
                count.setText("Count: " + counter);
                SharedPreferences.Editor editor = prefs.edit();
                editor.putInt("count", counter);
                editor.putString("note", note.getText().toString());
                editor.apply();
            }
        });
    }
}
```

The manifest declares package `com.example.counter`, versionCode 1, minSdk 21, targetSdk 30, an application labelled
`@string/app_name`, and one exported `.MainActivity` carrying `MAIN` plus `LAUNCHER`, with no permissions at all. The
layout is a vertical `LinearLayout` holding a `TextView` (`@+id/count`, text `Count: 0`), a `Button` (`@+id/increment`,
text `@string/increment`) and an `EditText` (`@+id/note`, hint `@string/note_hint`), and the strings are `app_name`
`Counter`, `increment` `Increment`, and `note_hint` `Write a note`. Signing used a `keytool` RSA-2048 SHA256withRSA key,
CN=Counter, O=Example, C=US, and `apksigner` verified v1, v2 and v3. Tool versions and every hash are in the paragraph
above; the signing key itself wasn't kept, so a rebuilt fixture will hash and pin differently even when its DEX matches.

`tests/apk/test_apk_real.aln` installs those bytes through the App Store with the signature required and the signer pinned,
launches with zero granted capabilities, taps Increment, types a note, taps again, and relaunches to find `Count: 2` and
the note intact. The runner, the native AOT module the CLI emits, and Node running zero-import Wasm32 all agree on text,
error and both rendered frames.

## Open Flood: A Real Game

Open Flood is the first third-party app this subset carries, and it landed on the third rung we considered: small,
disclosed adaptations to real open-source code, with the game's own logic intact. We didn't take a published APK. A
bounded spike over F-Droid games and calculators found the modern Gradle output doing more damage than the apps
themselves, since older packages stopped at unsigned alignment padding or ZIP ratio caps, one signed package used an
unsupported signature algorithm, and measurement copies then exposed AndroidX, floating point, exceptions, menus, file
IO, styled strings and hundreds of unsupported methods. Those measurement copies were never presented as published
inputs. Unmodified source wasn't practical either, because the promising apps still needed AppCompat, dialogs, runtime
view construction or broader graphics than an honest, bounded subset should pretend to have.

The upstream is [GunshipPenguin/open_flood](https://github.com/GunshipPenguin/open_flood) at commit
`57340b42f12a31d2392a199a4f7f6ea7e6e634ce`, Open Flood 1.0.0 by GunshipPenguin (Rhys RE). It's MIT licensed, and
`apps/open_flood_apk.aln` repeats the full license beside the bytes. We built the 16,885-byte APK directly with `aapt2`,
`javac`, `d8`, `zipalign` and `apksigner`, targeting minSdk 21 and targetSdk 30 without Gradle, R8 or library
desugaring. Its SHA-256 is `7bea4c95b12b1b8a4fb28b625b7e90faff519bdaaa96017b4e56195eb5385522`, and its signer
certificate is pinned as `f625dcade16d19c834fa8cb62baf3a528a5ea481b33d5eb01f62ec09cdddb445`. The compatibility
reporter now finds no unsupported opcodes, methods, fields or other findings in its 10 classes, 40 methods and 821 code
units, and the full verified parse accepts it.

### What stayed, and what changed

`GameSettings.java` is unchanged. `Game.java` loses one Java `assert`, while its board generation, recursive flood fill,
step budget and win check stay upstream. `FloodView.java` passes a reusable `Rect` to `drawRect` instead of using the
floating-point overload. The activity is where the visible compromises live:

- Plain `Activity` replaces AppCompat, and the settings and info screens are absent rather than stubbed. The board keeps
  upstream's default 18 x 18 grid and six colors, so those choices can't be changed in this build.
- The layout declares the six color buttons and a status line. Upstream built image buttons at runtime and showed
  end-of-game dialogs; here, the app's own "Excellent" or "Game Over" string appears in the status line, and New Game
  remains a real button. A finished flag keeps the dialog's one real rule, too: color taps do nothing after a win or
  loss until New Game, so the counter can't run past the end.
- Launcher and settings images, themes, menus and dialogs aren't emulated. Open Flood 1.0.0 also persisted nothing, so a
  relaunch honestly starts a fresh board instead of inventing a save feature later releases added.

### The runtime the game needed

The additions follow the same rule as Step 4: exact allowlists, caps, and no ambient authority. Heap arrays carry their
verified descriptor, so a `Paint[]` refuses a `Rect` at store time and the collector follows board rows. The verifier
admits exact `fill-array-data`, `const-class`, integer two-address arithmetic, and one narrow `Array.newInstance` shape
for `new int[n][m]`; general reflection still refuses. The host clock enters as explicit launch and touch input, keeps a
bounded long tag through `move-result-wide`, and seeds Java's published 48-bit `Random` algorithm. There isn't a general
long or floating-point runtime hiding behind that path.

Layouts can now use the name their resource table gives them, hold horizontal rows, and dispatch several listeners by
runtime class. A custom view has to be a defined `View` subclass with the inflater constructor, which runs before
`setContentView` returns. Every launch and successful tap ends with a measure and draw pass, so `invalidate` needs no
queue and frames stay deterministic. `Paint` and `Rect` are typed app objects, while the bridge owns the one live
`Canvas`. Only the view being measured may set a measured size, clamped to the space its band and viewport offer,
and drawing freezes that clip when it starts. A retained canvas goes stale by identity, translucent colors refuse
while recording, alpha zero draws nothing, and one operation budget covers the title, widgets and every custom view,
so the bridge can't record more operations than the surface allows. The surface also charges for the pixels each
operation touches, and that second limit can still refuse a recorded frame: 50 full 320x320 rectangles present
fine, while 120 pass the bridge and then fail surface validation with `ERR:BUDGET` (227). The host reports that
refusal instead of presenting a partial frame. Rows too narrow to draw don't take taps either. `MotionEvent`, paths, bitmaps, text drawing and transforms remain refused or absent.

### Evidence on Android and MobileOS

The test starts at host time `1767225600000`, a seed a KVM Android 11 emulator reproduced exactly by holding its guest
clock still during launch and verifying the screenshot before accepting an attempt. An independent model of Java's
`Random` and the flood rules predicts all 324 cells. `tests/apk/test_apk_flood.aln` compares the app's drawn board with
that model, plays colors `0 1 4 0 1 2 4 3`, checks that the current color spends no move, spends all 31 moves to reach
"Game Over" and confirms play really ends, reseeds through New Game, and installs the pinned APK through the store
with zero grants. A separate seed plays a full win, because finishing a game is what used to trap Wasm. The runner,
native AOT, the playground module and transpiled zero-import Wasm32 agree on the recorded and winning frames.
`docs/open-flood-evidence.md` records the image build, clock hold, tool versions, screenshot hashes, and the adapted
activity and layout in full.

The preview keeps the same boundary. `make build-web` creates `apk.wasm` from the checked-in hex, so CI doesn't need a
JDK, copies the full MIT notice beside it, and the page loads it only when a visitor asks for the game. That Wasm instance verifies the signer and package
again, runs with no grants or imports, and never shares memory with the shell's lock screen or consent state. The README
GIF pairs real emulator screenshots with frames read from that Wasm module at the same seed and moves; the chrome differs,
but the boards and counters don't.

## Security Boundaries and Scope

- **Signed vs unsigned entry points:** `apk-parse-signed-bundle` verifies APK Signature Scheme v2/v3 cryptographic
  integrity (unpinned), while `apk-parse-signed-bundle-pinned` additionally requires every verified signer certificate
  to match caller-supplied SHA-256 pins. Both refuse unsigned, tampered, or unsupported signing blocks fail-closed.
  `apk-parse-bundle` accepts plain gap-free PKZIP archives for host-side testing and offline transpilation (and still
  rejects any unverified signing-block gap via `zip_checked`).
- **Trusted principal identity:** Runtime authority, VFS, and network checks share one canonical reverse-DNS validator
  (`vfs-valid-third-party-pkg?`: `[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+`, refusing reserved `app.*`, `sys`, `sys.*`,
  `launcher`, `launcher.*`) bound to a host-verified app ID, never the APK's self-asserted manifest string alone.
- **Hard refusals (fail-closed):** JNI native libraries (`*.so`), multi-DEX (`classes2.dex`), `try/catch` handlers
  (`tries_size > 0`), user-class inheritance, undeclared fields, branch targets on `move-result*`, unresolved method calls,
  ambiguous/missing `MAIN`+`LAUNCHER` Activity, unmapped Android permissions, non-ASCII/control strings, plaintext
  `http://` or raw-IP URLs, unresolved or private-IP HTTPS targets, v3 proof-of-rotation lineage (`0x3ba06f8c`), runtime
  reflection / dynamic class loading, AppCompat and AndroidX beyond the layout tags already recognized, Kotlin, JNI,
  exceptions and `try/catch`, general longs and floating point, `MotionEvent`, paths and bitmaps, real networking,
  themes, drawables and densities, and `keytool` EC certificates (an upstream X.509 matter). Exceptions belong to Step 6, which is exactly
  why the Step 4 fixture is offline.
- **App Store / Package Sandbox wiring:** Verified pure-DEX APKs install alongside native MobileOS apps through
  `core/pkg_sandbox.aln` and `apps/app_store.aln` with mandatory manifest-to-APK binding, optional mandatory APK v2/v3
  signature and certificate SHA-256 pinning, zero ambient capabilities at install/launch, live P4 capability
  enforcement, and fail-closed invalidation on upgrade, uninstall, or publisher key revocation.

## Usage

```sh
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  hal/linux/apk_transpile.aln --require-signed --pin-cert-sha256 <64-hex-sha256> \
  path/to/signed.apk out/app.aln apps.transpiled_app
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_transpiler.aln
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_step2.aln
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_store_install.aln
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  hal/linux/apk_transpile.aln --report-compat path/to/signed.apk
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_real.aln
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_flood.aln
make build-web ALIEN_HOME="$ALIEN_HOME"
"$ALIEN_HOME/build/alien-run" --lib-dir "$ALIEN_HOME/lib" --lib-dir . \
  tests/apk/test_apk_web.aln
```
