# Proposal

## Why

The recent iOS physical-device build fix showed that Dala's build scripts and build orchestration can drift from the current Rust/NIF native artifact layout (launcher/NIF staticlibs, bridge sources, and artifact paths). Similar drift can exist in other iOS and Android build surfaces across the Dala toolchain and templates, causing confusing build failures or silently stale native wiring.

## What Changes

- Audit iOS native build scripts/generation across `dala_dev`, `../dala`, and `../dala_new` for stale Rust/NIF launcher, NIF staticlib, and Dala iOS bridge/capability source references; update them to match the current Dala native layout and fail with actionable errors when required artifacts are missing.
- Audit Android native build orchestration/templates across `dala_dev`, `../dala`, and `../dala_new` for stale Rust/NIF artifact names, paths, and outputs (including `libdala_nif`/`libdala_beam` staticlib/shared-library wiring and cargo/cargo-ndk/CMake/Gradle references); update them to match the current Dala native layout and produce actionable errors when required artifacts are missing.
- Add/adjust tests where the affected build logic is script generation or Elixir orchestration (especially in `dala_dev`) to lock expected artifact names/paths and failure messages.
- Scope is limited to build scripts/orchestration that compile, link, or package native Rust/NIF artifacts; OTP cross-compile release scripts under `scripts/release/` are excluded unless a direct Dala Rust/NIF artifact-layout reference is found.

## Capabilities

### New Capabilities
- `android-native-build-artifacts`: Android native build orchestration and templates compile/package current Dala Rust/NIF artifacts using the expected names, paths, and outputs, with actionable missing-artifact failures.

### Modified Capabilities
- `ios-native-build`: Extend iOS native build requirements beyond the generated physical-device script to cover simulator/device build scripts, generators, and templates that must stay aligned with the current Dala Rust launcher/NIF staticlib and bridge-source layout.

## Impact

- `dala_dev`: `lib/dala_dev/build/ios/script.ex`, iOS/Android native build orchestration under `lib/dala_dev/native_build*.ex` and related build helpers, and tests covering generated scripts/build command wiring.
- `../dala`: example/reference iOS build scripts (e.g. `examples/verify_app/ios/build.sh`) and Android native build wiring that references Dala Rust/NIF artifacts.
- `../dala_new`: iOS build script templates/build-step generation (`priv/templates/dala.new/ios/build.sh.eex`, `lib/dala_new/ios_build_steps.ex`) and Android Gradle/CMake templates referencing Dala Rust/NIF artifact names/paths.
- No public Mix task API changes expected; no OTP runtime packaging/release-script changes intended.
