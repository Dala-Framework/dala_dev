# Proposal

## Why

`mix dala.deploy --native --device <udid>` fails for physical iOS builds because `DalaDev.Build.Ios.Script.build_device_sh/0` (in `dala_dev`) generates an `ios/build_device.sh` that still compiles removed ObjC/C launcher sources (`ios/dala_nif.m`, `ios/dala_beam.m`, `ios/driver_tab_ios.c`). Current `deps/dala` iOS native layout is Rust-based (`ios/rust` → `libdala_beam_ios.a`, `native/dala_nif` → `libdala_nif.a`), so the generated script cannot compile on current Dala versions.

## What Changes

- Update `dala_dev` iOS physical-device build script generation (`DalaDev.Build.Ios.Script.build_device_sh/0`) to use the current Rust-based Dala iOS launcher/NIF build+link pattern for `aarch64-apple-ios` (device), matching the migrated simulator/build pattern already used by generated `ios/build.sh`.
- Remove stale ObjC/C source compilation/link references (`dala_nif.m`, `dala_beam.m`, `driver_tab_ios.c`) from the generated device script and replace them with Rust staticlib build/link steps (`libdala_beam_ios.a`, force-loaded `libdala_nif.a`).
- Align generated device-script native inputs with current Dala iOS bridge requirements (compile/link required Dala ObjC capability/compat sources present in `deps/dala/ios`, and link required Apple frameworks) so the device script matches the supported native surface.
- Update the stale iOS release build script in `dala_dev` (`DalaDev.Release.Script`) that still references removed `dala_nif.m`/`dala_beam.m`/`driver_tab_ios.c`, keeping release/device native packaging consistent with the same Rust layout.
- Add/adjust automated coverage in `dala_dev` for generated device-script content (and release-script content where covered) to prevent regression to removed native source filenames.

## Capabilities

### New Capabilities
- `ios-native-build`: Generated iOS physical-device native build scripts compile and link the current Dala Rust-based launcher/NIF artifacts and required iOS bridge sources for the selected device target.

### Modified Capabilities

## Impact

- Affected code (target repo: `dala_dev`): `lib/dala_dev/build/ios/script.ex`, `lib/dala_dev/native_build.ex` (only if build wiring needs adjustment), `lib/dala_dev/release/script.ex`, related tests under `test/`.
- Affected generated artifact (consumer projects): `ios/build_device.sh` regenerated on `mix dala.deploy --native --device ...` / native build path.
- No Dala runtime API changes in `dala`; no wire/protocol changes.
- Cross-repo note: fix is implemented in `dala_dev`; generated example apps outside this repo (e.g. `test_proj/examples/hello4`) recover by regenerating/rerunning native deploy after `dala_dev` is updated.
