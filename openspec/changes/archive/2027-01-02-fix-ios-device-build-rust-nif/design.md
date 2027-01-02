# Design

## Context

See `proposal.md` for motivation.

- The physical-device iOS build path in `dala_dev` generates `ios/build_device.sh` (`DalaDev.Build.Ios.Script.build_device_sh/0`, invoked by `DalaDev.NativeBuild.build_ios_physical/2`) and runs it. It currently compiles removed legacy Dala sources (`deps/dala/ios/dala_nif.m`, `deps/dala/ios/dala_beam.m`, `deps/dala/ios/driver_tab_ios.c`) and does not build/link the Rust staticlibs that replaced them.
- Current Dala iOS layout (`deps/dala`) is Rust-based: `ios/rust` builds `libdala_beam_ios.a` (BEAM launcher + driver tab) and `native/dala_nif` builds `libdala_nif.a` (NIF/FFI bridge symbols). A migrated simulator script (`test_proj/examples/hello4/ios/build.sh`) already uses this pattern for `aarch64-apple-ios-sim` and force-loads the NIF archive.
- The generated device script also omits Dala ObjC bridge/capability sources that the migrated sim script compiles/links (`DalaCompat.m`, Bluetooth/CoreML/Motion/NFC managers and C interfaces) and omits corresponding frameworks.
- `DalaDev.Release.Script` (`lib/dala_dev/release/script.ex`) contains the same stale `dala_nif.m`/`dala_beam.m`/`driver_tab_ios.c` compile/link pattern for iOS device release packaging.
- Target code lives in `dala_dev`; this OpenSpec change is planned and tracked in `dala_dev`.

## Goals / Non-Goals

**Goals:**
- Make generated physical-device iOS builds compile/link against current `deps/dala` Rust iOS artifacts for `aarch64-apple-ios`.
- Keep device-specific behavior intact (signing/provisioning, install/skip-install, EPMD static link + NO_DAEMON fork guard, OTP bundle layout).
- Keep iOS release script generation consistent with the same Rust native layout.
- Add regression tests in `dala_dev` that fail if removed legacy source names return to generated scripts.

**Non-Goals:**
- Changing Dala runtime/NIF behavior or the Rust iOS crates.
- Reworking simulator build generation (it is not generator-owned in the same way; migrated sim scripts already exist).
- Hand-patching generated example apps outside `dala_dev` (they regenerate by rerunning native deploy).
- Redesigning iOS signing/provisioning flow.

## Decisions

### 1. Mirror migrated sim Rust build/link pattern, retargeted for device
**Decision:** Replace legacy ObjC/C compile/link steps in `build_device_sh` with the same structure used by the migrated sim build: build `ios/rust` (`cargo build --release --target aarch64-apple-ios --lib`) to locate `libdala_beam_ios.a`; build `native/dala_nif` for `aarch64-apple-ios` with `RUSTFLAGS="-C link-arg=-undefined -C link-arg=dynamic_lookup"` to locate `libdala_nif.a`; link `RUST_LINK_ARGS` and force-load NIF archive (`-Xlinker -force_load`).

**Rationale:** This matches the layout already proven by the migrated sim script and current `deps/dala` sources. It minimizes invention.

**Alternatives considered:**
- *Patch only the missing `dala_nif.m` line*: insufficient; `dala_beam.m` and `driver_tab_ios.c` are also removed/migrated.
- *Generate a totally new device script design*: higher risk and unnecessary divergence from working sim pattern.

### 2. Compile/link required Dala bridge and capability ObjC sources like sim
**Decision:** Add conditional compilation for `DalaCompat.m` and Dala capability manager/C interface sources (`DalaBluetooth*`, `DalaCoreML*`, `DalaMotion*`, `DalaNFC*`) when present, and include resulting objects plus required Apple frameworks (CoreBluetooth/CoreML/CoreMotion/CoreNFC/SystemConfiguration as needed by those objects) in the device link command.

**Rationale:** Current device script omits these while current sim script includes them; omitting them risks missing-symbol/runtime capability regressions on device builds. Conditional `-f` checks keep script tolerant of source presence.

**Alternatives considered:**
- *Keep current minimal object list*: preserves a known gap versus supported iOS bridge surface.

### 3. Keep device-only concerns unchanged
**Decision:** Preserve existing device-only sections: iphoneos SDK/arm64 target flags, codesign/ldid/provisioning profile embedding, `ios-deploy` install path, `DALA_IOS_SKIP_INSTALL` behavior, static EPMD compilation, and the NO_DAEMON fork-guard patch.

**Rationale:** The reported failure is native source/layout mismatch before these concerns; changing them would add risk.

### 4. Apply the same Rust-layout migration to `DalaDev.Release.Script`
**Decision:** Update `DalaDev.Release.Script` iOS release build section to the same Rust staticlib compile/link pattern (device target), while retaining release-specific flags (`-DDALA_RELEASE`) and no-EPMD release behavior.

**Rationale:** It contains the same stale source references and would fail for the same reason.

**Alternatives considered:**
- *Leave release script for later*: leaves a known equivalent broken path.

### 5. Regression tests assert script content and absence of stale names
**Decision:** Add/adjust `dala_dev` tests to assert generated device script includes Rust staticlib build/link markers (`ios/rust`, `native/dala_nif`, `libdala_beam_ios.a`, `libdala_nif.a`, `-force_load`) and does not include `dala_nif.m`, `dala_beam.m`, or `driver_tab_ios.c`. Add equivalent assertion coverage for release script generation if that module has/needs tests.

**Rationale:** The failure is a static script-generation regression; string/structure assertions are cheap and directly preventive.

## Risks / Trade-offs

- [Rust iOS device target missing] → Script fails during cargo build; keep explicit error when expected staticlib is missing and surface the cargo command context. (Optional follow-up: actionable rustup hint, but avoid speculative behavior.)
- [Device script diverges from sim script over time] → Mitigation: mirror structure/comments where practical and add tests for key invariants.
- [Release script has slightly different shape than dev device script] → Mitigation: apply the same Rust artifact/link invariants, preserve release-only flags, and test generated output.
- [Capability source list drifts as Dala iOS bridge evolves] → Mitigation: use the same conditional source list pattern as sim script and keep test focused on required known sources/framework markers.

## Migration Plan

1. Implement generator/release-script updates in `dala_dev` with tests.
2. Regenerate `ios/build_device.sh` in affected consumer projects by rerunning `mix dala.deploy --native --device <udid>` (NativeBuild overwrites the generated script).
3. Rollback: revert the `dala_dev` change; previously generated scripts remain on disk until regenerated.

## Open Questions

- None. The target layout is confirmed by current `deps/dala/ios/rust`, `deps/dala/native/dala_nif`, and the migrated sim `build.sh` pattern.
