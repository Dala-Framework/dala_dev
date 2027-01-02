# Tasks

## 1. Device build script generation (`dala_dev`)

- [x] 1.1 Update `DalaDev.Build.Ios.Script.build_device_sh/0` (`dala_dev/lib/dala_dev/build/ios/script.ex`) to build/link the current Dala iOS Rust artifacts for `aarch64-apple-ios`: compile `ios/rust` (`libdala_beam_ios.a`) and `native/dala_nif` (`libdala_nif.a`, force-loaded) instead of removed `dala_nif.m`/`dala_beam.m`/`driver_tab_ios.c`; preserve device-only signing/install/EPMD sections. Verify by running `cd /Volumes/Manh500G1/Dala/dala_dev && mix test test/dala_dev/build/ios_script_test.exs`.
- [x] 1.2 Extend generated device script to compile/link required Dala iOS bridge sources present in `deps/dala/ios` (including `DalaCompat.m` and Bluetooth/CoreML/Motion/NFC manager + C interface sources when present) and required Apple frameworks, matching the supported simulator bridge surface. Verify with the same `mix test test/dala_dev/build/ios_script_test.exs` covering the expected source/framework markers.
- [x] 1.3 Add/adjust `dala_dev/test/dala_dev/build/ios_script_test.exs` to assert the generated script contains Rust build/link markers (`ios/rust`, `native/dala_nif`, `libdala_beam_ios.a`, `libdala_nif.a`, `-force_load`, `aarch64-apple-ios`) and does not contain `dala_nif.m`, `dala_beam.m`, or `driver_tab_ios.c`. Verify the test fails before/guards against stale names and passes after the generator update.

## 2. Release script generation (`dala_dev`)

- [x] 2.1 Update `DalaDev.Release.Script` (`dala_dev/lib/dala_dev/release/script.ex`) to use the same Rust-based Dala launcher/NIF artifact build/link pattern for iOS device release packaging while retaining release-only behavior (`-DDALA_RELEASE`, no EPMD). Verify by running `cd /Volumes/Manh500G1/Dala/dala_dev && mix test test/dala_dev/release/ios_script_test.exs test/dala_dev/release/ios_test.exs`.
- [x] 2.2 Add/adjust release-script tests (`dala_dev/test/dala_dev/release/ios_script_test.exs` and/or `dala_dev/test/dala_dev/release/ios_test.exs`) to assert no removed legacy source names (`dala_nif.m`, `dala_beam.m`, `driver_tab_ios.c`) and presence of required Rust artifact/link markers. Verify by running `cd /Volumes/Manh500G1/Dala/dala_dev && mix test test/dala_dev/release/ios_script_test.exs test/dala_dev/release/ios_test.exs`.

## 3. Integration verification

- [x] 3.1 Run focused `dala_dev` regression tests for the touched iOS build/release script generators (`cd /Volumes/Manh500G1/Dala/dala_dev && mix test test/dala_dev/build/ios_script_test.exs test/dala_dev/release/ios_script_test.exs test/dala_dev/release/ios_test.exs`) and confirm all pass. Verify command exits 0.
- [x] 3.2 Confirm no stale `dala_nif.m`/`dala_beam.m`/`driver_tab_ios.c` compile references remain in `dala_dev` iOS device build/release generation paths (`rg -n "dala_nif\\.m|dala_beam\\.m|driver_tab_ios\\.c" /Volumes/Manh500G1/Dala/dala_dev/lib/dala_dev/build/ios /Volumes/Manh500G1/Dala/dala_dev/lib/dala_dev/release`). Verify command returns no matches (or only intentional non-compile references, which must be documented).

## Workflow follow-up

- Regenerate `ios/build_device.sh` in affected consumer projects by rerunning `mix dala.deploy --native --device <udid>` after the `dala_dev` fix lands (NativeBuild overwrites the generated script).
- Optionally re-run the reported failing command (`bash /Volumes/Manh500G1/Dala/test_proj/examples/hello4/ios/build_device.sh <UDID>`) after regeneration to confirm end-to-end device build.
