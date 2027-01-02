# Design

## Context

`dala_dev` owns build orchestration (`DalaDev.NativeBuild`), prebuild (`DalaDev.Prebuild`), OTP runtime provisioning (`DalaDev.OtpDownloader`), iOS device script generation (`DalaDev.Build.Ios.Script`), and Mix task entry points. The in-repo `dala` scripts now accept canonical env/ABI/arch selectors; `dala_dev` must resolve and propagate those selections so it does not build/provision unselected targets.

Constraints: preserve existing defaults/flags, keep 16 KB Android alignment behavior, keep structured NativeBuild results/diagnostics, do not publish new OTP tarballs, and extend existing uncommitted `dala_dev` work without reverting it.

## Goals / Non-Goals

**Goals**
- One resolver for canonical environment selection and artifact mapping.
- Selected-only Android ABI prebuild/JNI/OTP provisioning and Gradle env wiring.
- iOS simulator arch resolution + OTP include validation; iOS device env wiring.
- `--target` on build/deploy/prebuild with conflict validation.
- Actionable structured diagnostics naming env/ABI/arch/prereq.

**Non-Goals**
- New OTP runtime cross-compilation/publishing for x86/x86_64.
- Reworking iOS signing/profile flow.
- Changing Android release signing or deploy transport semantics.

## Decisions

1. **Resolver in `DalaDev.Build.Targets`**: add pure functions (injectable device/host seams) returning `%{env, platform, abis|arch, otp_targets, gradle_env, script_env}`. Precedence: explicit `--target` > explicit `--device` (resolved type) > unambiguous connected device type > platform default. Mixed device types or platform/target mismatch => error.

2. **Android ABI mapping**: device default `["arm64-v8a","armeabi-v7a"]`; emulator default from connected emulator ABI or host arch (`arm64-v8a` on arm64, `x86_64` on x86_64). Supported ABIs: arm64-v8a/armeabi-v7a/x86_64/x86. `DalaDev.NativeBuild.AndroidRust` keeps device default but accepts `abis:`/env-derived lists and maps all supported ABIs.

3. **OtpDownloader explicit mapping**: map ABI->target id (`arm64-v8a`->`android-arm64`, `armeabi-v7a`->`android-arm32`, `x86_64`->`android-x86_64` only when supported; otherwise actionable unsupported-runtime error). Allow explicit runtime path override for selected ABI (used for Gradle/OTP inputs) and validate iOS simulator OTP include for requested arch (`aarch64-apple-iossimulator` / `x86_64-apple-iossimulator`).

4. **NativeBuild orchestration**: ensure JNI libs / OTP only for selected ABIs; pass `DALA_ANDROID_ABIS` and per-ABI OTP env vars to Gradle; copy runtime dirs only for selected ABIs (map x86_64/x86 dirs). For iOS simulator pass `DALA_BUILD_ENV=ios-simulator` and `DALA_IOS_SIM_ARCH`; for device set `ios-device`. Include resolved env/abis/arch in result/diagnostic data.

5. **Prebuild/task CLI**: `mix dala.prebuild --target ...` derives ABIs (explicit `--abis` wins). `mix dala.build/deploy --target ...` parsed/validated and forwarded into NativeBuild/Prebuild. Help/moduledoc updated.

6. **Generated device script**: `DalaDev.Build.Ios.Script` sets/validates `ios-device`, keeps signing/install/epmd/skip-install behavior, and invokes the target-aware Rust build script for device artifacts.

## Risks / Trade-offs

- **No prebuilt x86_64 Android OTP** -> explicit actionable error / override path, no arm64 fallback.
- **Mixed-device ambiguity** -> fail early, require explicit target.
- **Existing uncommitted dala_dev changes** -> extend, don't revert; run focused tests.

## Migration Plan

Land resolver + OTP/ABI plumbing, then orchestration/task wiring, then script generation. Rollback is revert; no persisted state migration.
