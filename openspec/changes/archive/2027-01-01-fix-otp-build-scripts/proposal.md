# Proposal

## Why

`mix dala.otp build` fails on two supported local-build paths reported from real use: Android arm64 cross-compile fails because the Android xcompile scripts do not set up the NDK toolchain environment expected by the OTP `xcomp` config (`NDK_ABI_PLAT`/toolchain `PATH`), producing a broken compiler name (`aarch64-linux--clang`) and configure failure; iOS device local build fails after packaging because `.tar.lz` extraction invokes `tarlz -xf ... --strip-components=1`, but the installed `tarlz` archiver (lzip/tarlz 0.33) does not support `--strip-components`.

## What Changes

- Fix `.tar.lz` OTP runtime extraction in `DalaDev.OtpDownloader` to be compatible with the `tarlz` archiver interface used to create archives, while preserving the existing "single top-level directory stripped into cache" layout.
- Fix Android OTP cross-compile scripts (`scripts/release/xcompile_android.sh`, `scripts/release/xcompile_android_arm32.sh`) to derive/export required NDK toolchain environment (NDK LLVM bin on `PATH`, default Android API/ABI platform value when unset) before `otp_build configure`, with actionable errors when required NDK tools are missing.
- Add/adjust tests covering tar.lz extraction command/flow and Android script environment setup assumptions (script-level or Elixir seam as appropriate).
- Keep archive format defaults and existing `tar.gz`/plain tar extraction behavior unchanged.

## Capabilities

### New Capabilities

<!-- None. Bugfix restoring existing behavior. -->

### Modified Capabilities

<!-- None (no spec-level behavior change; fixes make existing requirements pass). -->

## Impact

- Affected code: `lib/dala_dev/otp_downloader.ex` (archive extraction), `scripts/release/xcompile_android.sh`, `scripts/release/xcompile_android_arm32.sh` (NDK env setup), possibly shared script helpers/docs if needed.
- Affected workflows: `mix dala.otp build --target android-arm64|android-arm32`, `mix dala.otp import`/provisioning for `.tar.lz` tarballs, local fallback extraction for iOS/Android tar.lz artifacts.
- No API or dependency changes; no archive format change.
