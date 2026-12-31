# Tasks

## 1. Alignment checker

- [x] 1.1 Add `scripts/release/check_android_16kb.py` that scans files/directories, detects ELF binaries by magic (not `.so` suffix), reports per-file `PT_LOAD` alignment, and exits non-zero when any checked ELF has `PT_LOAD` alignment below `--min-align` (default 16384). Verify by running `python3 scripts/release/check_android_16kb.py --help` and a smoke check that a non-ELF file is reported as skipped/non-ELF while an ELF fixture with 0x1000 alignment is reported BAD (exit 1) and one with 0x4000 is reported OK (exit 0).
- [x] 1.2 Document checker usage in the script header/comments (inputs, exit behavior) so release operators can run it manually. Verify the header includes a directory-scan example covering `erts-*/bin`.

## 2. Android cross-compile script verification

- [x] 2.1 Update `scripts/release/xcompile_android.sh` to use the in-repo checker (`$(dirname "$0")/check_android_16kb.py`) and to verify `$RELEASE_ROOT/erts-$ERTS_VSN/bin` as a directory scan (covering non-`.so` executables such as `erl_child_setup`, `epmd`, `inet_gethost`), failing with a clear error when verification fails. Verify with `rg -n "check_android_16kb.py|erts-\\$ERTS_VSN/bin" scripts/release/xcompile_android.sh` shows the local checker and directory-scan path (no `*.so`-only glob).
- [x] 2.2 Update `scripts/release/xcompile_android_arm32.sh` with the same local-checker and directory-scan verification. Verify with `rg -n "check_android_16kb.py|erts-\\$ERTS_VSN/bin" scripts/release/xcompile_android_arm32.sh` shows the local checker and directory-scan path (no `*.so`-only glob).

## 3. Release documentation

- [x] 3.1 Update `build_release.md` Android 16 KB alignment section to show the corrected directory-based verification command (and note it covers non-`.so` ERTS executables). Verify the doc no longer instructs `*.so`-only verification for Android OTP erts bin.

## 4. Integration verification

- [x] 4.1 Run `bash -n scripts/release/xcompile_android.sh scripts/release/xcompile_android_arm32.sh` and `python3 -m py_compile scripts/release/check_android_16kb.py` to confirm scripts/checker are syntactically valid. Verify both commands exit 0.

## Workflow follow-up

- Rebuild Android OTP arm64/arm32 runtimes with the updated scripts, confirm alignment verification passes for ERTS bin executables, then repackage/publish new OTP runtime tarballs so apps pick up compliant binaries.
