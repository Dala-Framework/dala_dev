# Tasks

## 1. Fix tar.lz OTP runtime extraction

- [x] 1.1 Update `DalaDev.OtpDownloader` `.tar.lz` extraction to use a `tarlz`-compatible command (no `--strip-components`) and manually strip the single extracted top-level directory into the destination cache dir, returning actionable errors for unexpected archive layout. Verify with targeted unit tests that exercise extraction/layout handling for `.tar.lz`.
- [x] 1.2 Add/adjust `test/dala_dev/otp_downloader_test.exs` coverage for `.tar.lz` extraction success (single top-level dir stripped) and failure on unexpected layout; keep existing `.tar.gz`/plain tar extraction expectations unchanged. Verify with `mix test test/dala_dev/otp_downloader_test.exs`.

## 2. Fix Android NDK toolchain env in xcompile scripts

- [x] 2.1 Update `scripts/release/xcompile_android.sh` and `scripts/release/xcompile_android_arm32.sh` to compute the NDK LLVM prebuilt bin directory from `ANDROID_NDK`, fail with an actionable message when missing, prepend it to `PATH`, and export `NDK_ABI_PLAT` defaults only when unset (`android21` for arm64, `androideabi21` for arm32). Verify with `bash -n` on both scripts and a scripted shell check that the expected exports/defaulting logic is present.
- [x] 2.2 Add/update tests (or a focused script-level assertion test) covering the Android NDK env/defaulting contract used by the xcompile scripts, including "does not override user-set NDK_ABI_PLAT". Verify with the targeted test command for that test file.

## 3. Integration verification

- [x] 3.1 Run focused verification for touched areas (`mix test test/dala_dev/otp_downloader_test.exs` and any new/updated script test) and confirm `mix compile --warnings-as-errors` still passes for the project. Verify command outputs are clean.
