# Tasks

## 1. ELF alignment validation primitive

- [x] 1.1 Add a small Android ELF 16 KB alignment checker module (ELF magic, 32/64-bit little-endian PT_LOAD parsing, min align 16384) and verify unit tests cover aligned, misaligned, non-ELF, and missing-file cases.
- [x] 1.2 Add a helper that checks the required Android OTP ERTS helper executables (`erl_child_setup`, `epmd`, `inet_gethost`) inside an OTP runtime dir and returns per-file alignment evidence; verify unit tests cover a runtime-shaped fixture with one misaligned helper.

## 2. OTP runtime cache validation and import/build surface

- [x] 2.1 Update `DalaDev.OtpDownloader` Android runtime validity to reject cached/imported runtimes whose required ERTS helper executables are not 16 KB-aligned (while preserving existing iOS device extras validation), and verify `mix test` covers `status/1` reporting invalid and `import_tarball/2` rejecting the misaligned runtime without leaving a broken cache entry.
- [x] 2.2 Ensure OTP provisioning/build/import error messages surface the 16 KB alignment reason and point to the explicit OTP workflow (`mix dala.otp status/clear/import/build --target android-arm64|android-arm32`); verify tests assert the actionable remediation text.

## 3. Android packaging guard and diagnostics

- [x] 3.1 Guard Android ERTS helper packaging (`ensure_jni_libs` / adjacent Android build path) so a misaligned helper is not silently copied into `jniLibs`; verify tests or a focused harness exercise the failure path with an actionable diagnostic naming the file, ABI, and runtime source.
- [x] 3.2 Add a reusable Android native-library 16 KB scan/diagnostic helper that attributes offenders (OTP helper, Dala-owned Rust lib, or app/third-party lib) with source-appropriate remediation; verify unit tests cover each attribution class and the reported observed alignment.
- [x] 3.3 Wire the scan/diagnostic into the most appropriate developer-facing Android workflow (build/prebuild/doctor path selected during implementation) without blocking unrelated non-Android targets; verify the selected command reports the diagnostic in CLI/JSON output where that workflow already supports structured diagnostics.

## 4. Release/docs alignment

- [x] 4.1 Align release/build documentation and release scripts with the 16 KB contract (confirm `check_android_16kb.py` / xcompile scripts remain the source of truth for OTP release builds, and document the cache invalidation/re-provision steps for existing users); verify the documented commands/paths exist.
- [x] 4.2 Add or update developer-facing guidance for non-OTP offenders reported in the wild (app-owned NIF linker flags, upgrading CameraX/ML Kit AARs that ship misaligned JNI libs) so the diagnostic remediation is consistent; verify the guidance matches the implemented diagnostic wording.

## 5. Verification

- [x] 5.1 Run focused tests for OTP downloader, native build/android packaging, and any new diagnostic module (`mix test` paths covering changed areas) and confirm they pass.
- [x] 5.2 Run `openspec validate android-16kb-page-compat --strict` (or the equivalent validation command for this repo) and fix any spec-format issues until it passes.

## Workflow follow-up

- Rebuild and publish 16 KB-compliant Android OTP runtime tarballs for supported Android targets, then confirm `mix dala.otp status` reports the refreshed runtimes as usable.
- Archive the change after the project's review requirements are satisfied.
