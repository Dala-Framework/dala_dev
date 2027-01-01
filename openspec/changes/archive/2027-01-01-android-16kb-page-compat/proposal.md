# Proposal

## Why

Android 15+ / Google Play requires 64-bit native libraries to be 16 KB ELF page-aligned. A real-device Android compatibility check reported non-16KB libraries in a Dala-built app (`liberl_child_setup.so`, `libinet_gethost.so`, `libepmd.so`, `libhello2.so`, and third-party CameraX/ML Kit JNI libs), which blocks compliant distribution and can break on 16 KB-page devices. Dala's Android OTP cross-compile scripts and Dala-owned Rust Android build already carry 16 KB linker flags, but the end-to-end provisioning/packaging path does not validate that the OTP runtime artifacts actually satisfy the requirement, so stale or non-compliant runtimes can still be packaged into APKs.

## What Changes

- Define Android 16 KB page-size compatibility as an explicit contract for Android native ELF artifacts that dala_dev produces or packages (OTP ERTS helper executables copied into `jniLibs`, and Dala Android Rust artifacts built by dala_dev).
- Add validation so Android OTP runtime packages/caches are treated as unusable when their packaged ERTS helper executables are not 16 KB-aligned, forcing re-provisioning (re-download, import of a fixed tarball, or local rebuild) instead of silently reusing a stale runtime.
- Add actionable diagnostics for Android 16 KB alignment failures that name the offending `.so`/ELF file(s), report observed alignment, and attribute remediation by source: rebuild/re-import OTP runtime (ERTS helpers), rebuild app/Dala Rust NIF with 16 KB linker flags (project-owned NIFs), or upgrade the third-party Android dependency that ships the library (e.g. CameraX/ML Kit AARs).
- Reuse/align with the existing `scripts/release/check_android_16kb.py` alignment check where practical so release-time and developer-time validation use the same rule.
- Out of scope: changing third-party prebuilt binaries inside vendor AARs; changing iOS packaging; silently patching arbitrary non-owned ELF binaries.

## Capabilities

### New Capabilities
- `android-16kb-page-compatibility`: Ensure Android native libraries produced or packaged by dala_dev are 16 KB page-aligned, and report actionable diagnostics when packaged Android native libraries are not compatible.

### Modified Capabilities
- `otp-runtime-package-management`: Android OTP runtime package validity/status/import must treat 16 KB-misaligned ERTS helper executables as not usable, so cached/prebuilt/imported Android runtimes cannot pass validation unless they satisfy the Android 16 KB page-size requirement.

## Impact

- Affected code: `lib/dala_dev/otp_downloader.ex` (cache validation / schema), `lib/dala_dev/native_build.ex` (`ensure_jni_libs` / Android packaging), `lib/dala_dev/native_build/android_rust.ex` (already sets flags; may need verification/reporting), `lib/mix/tasks/dala.otp.ex` and OTP provisioning error surfaces, Android deploy/release/prebuild diagnostics.
- Affected scripts/tooling: `scripts/release/check_android_16kb.py`, `scripts/release/xcompile_android*.sh`, release tarball/build docs.
- Affected systems: prebuilt OTP runtime artifacts published under the Dala OTP release tag may need to be rebuilt/re-published with 16 KB-aligned ERTS executables; existing user caches for affected Android OTP targets must be invalidated.
- User-visible behavior: old cached Android OTP runtimes that were previously accepted may become `invalid` until re-provisioned; build/prebuild/deploy failures become more explicit about 16 KB alignment.
