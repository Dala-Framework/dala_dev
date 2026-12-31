# Design

## Context

The Android OTP cross-compile scripts (`scripts/release/xcompile_android.sh`, `xcompile_android_arm32.sh`) already export 16 KB link flags (`-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`) and attempt post-build verification. The verification is ineffective for the reported failure mode: the scripts glob only `erts-*/bin/*.so`, and the external checker they invoke (`dala/scripts/check_android_16kb.py`, outside this repo) skips non-`.so` filenames. OTP ERTS helper executables (`erl_child_setup`, `epmd`, `inet_gethost`, and other bin executables such as `erlexec`/`beam.smp`) are ELF binaries without a `.so` suffix in the OTP build output; Dala packages them into Android `jniLibs/` as `lib*.so`, preserving the misaligned ELF segments. See proposal.md - Why.

Constraints:
- The fix must be self-contained within this repo's release scripts (repo-local change scope).
- Verification must run on macOS/Linux host environments used for cross-compiles (Python 3 is available).
- Must not change OTP tarball layout or runtime packaging conventions.

## Goals / Non-Goals

**Goals:**
- Make Android OTP build verification detect misaligned ELF executables regardless of filename suffix.
- Fail Android cross-compile scripts when any shipped/runtime-packaged OTP ELF binary is below 16 KB `PT_LOAD` alignment.
- Keep verification usable from both the scripts and documented manual release steps.

**Non-Goals:**
- Fixing third-party AAR/native dependency `.so` alignment (ML Kit etc.).
- Rebuilding/publishing new OTP tarballs as part of this planning change.
- Changing Android app packaging code in the Dala runtime repo.
- Modifying OTP source or NDK toolchain selection beyond existing link flags.

## Decisions

### 1. Add a self-contained checker in `scripts/release/`
Add `scripts/release/check_android_16kb.py` in this repo and have Android xcompile scripts invoke it via `$(dirname "$0")/check_android_16kb.py`.

- **Why:** The current checker lives in the sibling `dala` repo and is coupled by a fragile relative path; this repo owns the release scripts and needs deterministic verification. A local checker makes the scripts self-contained.
- **Alternatives:** (a) Fix `dala/scripts/check_android_16kb.py` only — out of this repo's edit scope and still fragile path. (b) Inline python in shell scripts — duplicates logic and is harder to maintain. (c) Keep external checker and only change glob — still misses because the external checker skips non-`.so`.

### 2. Check ELF magic, not filename extension
The checker SHALL inspect any regular file that is an ELF binary (or any file explicitly passed that exists), and it SHALL NOT skip files because they lack `.so`. Directory arguments are scanned recursively; ELF detection is based on file content/magic.

- **Why:** The reported non-compliant binaries are `erl_child_setup`, `epmd`, `inet_gethost` (no `.so` suffix). Filename-based filtering caused the false negative.
- **Alternatives:** (a) Keep `.so` filter and also hardcode known names — misses future executables/NIFs. (b) Only check a hardcoded list — brittle. Content-based ELF detection is cheap and complete.

### 3. Verify the full ERTS bin directory (and keep script failure explicit)
Xcompile scripts will run the checker against `$RELEASE_ROOT/erts-$ERTS_VSN/bin` (directory scan) so all executables in the shipped bin directory are covered. The script will fail with a clear error if the checker reports any misaligned binary.

- **Why:** Directory scan covers `beam.smp`, `erlexec`, `erl_child_setup`, `epmd`, `inet_gethost`, and any other ELF binaries present, without relying on shell globs.
- **Alternatives:** (a) Pass `*.so` glob only — current bug. (b) Pass an explicit list — easy to forget new binaries.

### 4. Update build_release.md verification commands
Document the directory-based check (and the in-repo checker path) so manual release runs use the same verification as scripts.

- **Why:** The doc currently shows `*.so` globs, which repeats the gap.

## Risks / Trade-offs

- [Checker flags a non-runtime ELF unexpectedly] → Limit default scan to `erts-*/bin` in scripts; checker reports file path so failures are actionable. Directory scan can be narrowed if needed.
- [Python 3 missing on build host] → Script already uses `python3`; keep explicit error/warning behavior consistent and fail when checker cannot run.
- [Existing published OTP tarballs remain non-compliant] → Documented in proposal; new compliant tarballs must be rebuilt/published after the fix (operational follow-up, not code).
- [External dala checker remains unfixed] → In-repo checker removes dependency for dala_dev release scripts; dala repo checker can be aligned separately.

## Migration Plan

1. Land script/checker/doc changes in dala_dev.
2. Re-run Android OTP cross-compiles (arm64/arm32) with the updated scripts.
3. Confirm verification passes for all ERTS bin ELF binaries.
4. Repackage and publish new Android OTP runtime tarballs.
5. Rebuild affected Android apps so they pick up the new runtime binaries.

Rollback: revert the script/checker changes; no data migration. Existing tarballs remain usable on 4 KB-page devices but still non-compliant for 16 KB environments.

## Open Questions

- Should the checker also scan `lib/*/priv` inside the OTP release for NIF `.so` files by default, or remain scoped to `erts-*/bin` as in current scripts? (Either is safe; bin coverage addresses the reported issue.)
