# Proposal

## Why

Android 15+ devices/environments with 16 KB page sizes require packaged native libraries to have ELF `PT_LOAD` alignment >= 16 KB, and Google Play enforces this for compatible apps. Real-device installs of Dala-based Android apps report non-compliant OTP runtime binaries (`liberl_child_setup.so`, `libepmd.so`, `libinet_gethost.so`, alignment 0x1000) that originate from Dala's published Android OTP runtime tarballs, so the Android OTP cross-compile/release pipeline must produce and verify 16 KB-aligned artifacts.

## What Changes

- Fix Android OTP release verification to check the actual ELF binaries shipped as Android `lib*.so` helpers (`erl_child_setup`, `epmd`, `inet_gethost`) and other erts executables, not only files matching `*.so`.
- Make the 16 KB alignment check fail when any checked Android OTP ELF binary has `PT_LOAD` alignment below 16 KB, with actionable output identifying the offending file.
- Update Android cross-compile scripts (`xcompile_android.sh`, `xcompile_android_arm32.sh`) to run the corrected alignment verification against the produced erts binaries.
- Update release documentation (`build_release.md`) to show the corrected verification command for Android OTP builds.
- Keep the existing 16 KB link flags (`-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`) as the build-time control; this change hardens verification so misaligned OTP artifacts are not packaged/published silently.
- Out of scope: third-party `.so` files bundled by app dependencies (for example ML Kit `libbarhopper_v3.so`, `libimage_processing_util_jni.so`, `libverifyapp.so`), which are not produced by Dala's OTP runtime pipeline.

## Capabilities

### New Capabilities
- `android-otp-16kb-alignment`: Android OTP runtime build/release artifacts are linked and verified for 16 KB ELF page alignment so packaged runtime executables/NIFs are compatible with 16 KB-page Android environments.

### Modified Capabilities
<!-- None. Existing specs cover OTP runtime build fallback/package management workflows, not Android ELF alignment requirements for release-built OTP artifacts. -->

## Impact

- Affected code: `scripts/release/xcompile_android.sh`, `scripts/release/xcompile_android_arm32.sh`, `build_release.md`; may require a small adjustment to the alignment checker used by these scripts (`/Volumes/Manh500G1/Dala/dala/scripts/check_android_16kb.py`, outside this repo) or an in-repo checker invocation that inspects ELF files regardless of `.so` suffix.
- Affected artifacts: published Android OTP runtime tarballs (`otp-android-*.tar.*`, `otp-android-arm32-*.tar.*`) and the runtime executables they contain (`erl_child_setup`, `epmd`, `inet_gethost`, `erlexec`, `beam.smp`, and any ELF `.so`).
- Dependencies/systems: Android NDK/clang linker flags, OTP cross-compile build, release packaging scripts, Android APK packaging that renames ERTS executables to `lib*.so` in `jniLibs/`.
- Risk: low code risk (script/check changes) but release-process impact; a rebuilt Android OTP runtime must be published for apps to pick up compliant binaries.
