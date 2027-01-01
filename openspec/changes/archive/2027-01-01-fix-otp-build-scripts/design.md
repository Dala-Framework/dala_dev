# Design

## Context

See `proposal.md` (Why). Current behavior observed in code/logs:

- `DalaDev.OtpDownloader.extract_command/2` (`lib/dala_dev/otp_downloader.ex`) extracts `.tar.lz` with `{"tarlz", ["-xf", tarball, "-C", dest_dir, "--strip-components=1"]}`. On macOS/Homebrew, `tarlz` is the lzip archiver (v0.33) which supports `-x/-C/-f` but not `--strip-components`; extraction fails with `unrecognized option '--strip-components=1'`.
- `scripts/release/_lib.sh` creates `.tar.lz` archives with `tarlz -cf ...` and the tarballs contain one top-level directory (`$BASE`), so extraction must strip that top level.
- `scripts/release/xcompile_android.sh` and `xcompile_android_arm32.sh` set `ANDROID_NDK` and 16 KB LDFLAGS, then run `otp_build configure --xcomp-conf=...`. The OTP xcomp confs (`xcomp/erl-xcomp-arm64-android.conf`, `xcomp/erl-xcomp-arm-android.conf`) compute `CC` from `NDK_ABI_PLAT` (e.g. `aarch64-linux-$NDK_ABI_PLAT-clang`); when `NDK_ABI_PLAT` is unset this becomes `aarch64-linux--clang`. The scripts also do not add the NDK LLVM toolchain bin to `PATH`, so even a correctly named compiler would not be found.
- Existing specs already require local OTP build/provisioning/import workflows to work for supported targets (`openspec/specs/local-otp-runtime-build/spec.md`, `openspec/specs/otp-runtime-package-management/spec.md`).

## Goals / Non-Goals

**Goals:**
- Make `.tar.lz` runtime extraction work with the installed `tarlz` archiver while preserving the cached runtime layout.
- Make Android xcompile scripts set up the minimum NDK toolchain env needed by stock OTP xcomp confs, with actionable failures when NDK/toolchain is unusable.
- Preserve existing behavior for `.tar.gz`/plain tar and for users who already export the relevant env vars.

**Non-Goals:**
- Changing OTP archive format defaults (`tar.lz` remains default).
- Reworking OTP xcomp confs inside OTP source (they are external to this repo).
- Fixing unrelated iOS/Android build issues beyond the reported failures.
- Adding new CLI flags.

## Decisions

### 1) Strip tar.lz top-level directory in Elixir instead of `--strip-components`

**Decision:** For `.tar.lz`, extract with `tarlz -xf <tarball> -C <tmp_dir>` (no `--strip-components`), then move the extracted top-level directory contents into `dest_dir` and remove the temp dir. Reuse/implement a small helper so the "single top-level dir" assumption remains explicit and errors are actionable when layout is unexpected.

**Rationale:** Matches the real `tarlz` CLI and keeps extraction compatible with the same tool family used by `_lib.sh` creation. Avoids shell piping (`lzcat | tar`) and avoids depending on `lzip` binary name differences.

**Alternatives considered:**
- `lzip -dc | tar --strip-components=1`: portable when lzip+tar exist, but requires pipe handling (`System.cmd` cannot pipe), and `lzip` binary is not present on the reporting machine.
- `tar --lzip ...`: not portable on macOS bsdtar.
- Manual strip for all archive types: possible cleanup, but unnecessary risk; keep `.tar.gz` path behavior stable.

### 2) Android scripts export NDK toolchain PATH and default `NDK_ABI_PLAT`

**Decision:** In both Android xcompile scripts, compute the NDK LLVM prebuilt bin dir (`$ANDROID_NDK/toolchains/llvm/prebuilt/<host>-x86_64/bin`) as arm32 already does for asn1, verify it exists, export it on `PATH`, and export `NDK_ABI_PLAT` with a default only when unset (`android21` for arm64, `androideabi21` for arm32, matching NDK r27 clang naming and existing arm32 asn1 target). Log the selected values.

**Rationale:** The OTP xcomp confs already consume `NDK_ABI_PLAT`; scripts own the NDK/toolchain discovery and can provide safe defaults without editing OTP source. Preserving user-provided `NDK_ABI_PLAT` avoids breaking custom setups.

**Alternatives considered:**
- Pass CC/CXX/AR explicitly as env/args to bypass conf: duplicates/conflicts with OTP conf logic and is easier to drift.
- Require users to manually export env vars only: works but keeps the reported sharp edge; scripts already know `ANDROID_NDK`.
- Edit OTP source xcomp confs: outside this repo/user-controlled source checkout.

## Risks / Trade-offs

- [Risk] Default API level (`21`) is wrong for a user's required min/NDK setup → Mitigation: only default when unset; document/log value; keep env override.
- [Risk] Tarball contains unexpected multiple top-level entries → Mitigation: fail with actionable extraction-layout error (existing validation also catches missing `erts-*`).
- [Risk] NDK prebuilt host tag differs from `<uname -s lower>-x86_64` on uncommon hosts → Mitigation: keep existing pattern used by arm32; fail with clear "NDK toolchain bin not found" message including expected path.
- [Risk] OTP xcomp conf has other stale values (e.g. `LD`) on some NDKs → Mitigation: out of scope for this report; CC/PATH fix addresses the observed failure and we will surface remaining configure errors through existing script failure reporting.

## Migration Plan

- Land code/script changes with tests.
- Users rerun `mix dala.otp build --target android-arm64 ...` or the failing iOS-device build; no cache migration needed (bad cache entries are already absent/invalid).
- Rollback: revert the commit; existing prebuilt-download path remains unaffected.

## Open Questions

<!-- None. The reported failures have concrete evidence and the fixes are bounded. -->
