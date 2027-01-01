# Design

## Context

See `proposal.md` - Why. The Android build already has partial 16 KB mitigation: `scripts/release/xcompile_android.sh` and `xcompile_android_arm32.sh` export `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384` and run `scripts/release/check_android_16kb.py`; `DalaDev.NativeBuild.AndroidRust` passes the same linker args via `RUSTFLAGS` for Dala-owned Rust artifacts. `DalaDev.OtpDownloader.valid_otp_dir?/2` currently validates Android OTP runtimes only by presence of `erts-*` (and iOS device extras for iOS device), so old cached Android runtimes built before the 16 KB fix remain accepted. `DalaDev.NativeBuild.ensure_jni_libs/3` copies ERTS helper executables (`erl_child_setup`, `epmd`, `inet_gethost`) into `android/app/src/main/jniLibs/<abi>/lib*.so` without alignment validation.

The reported real-device warning named three source classes: OTP ERTS helpers (misaligned `LOAD` segments), an app-owned NIF (`libhello2.so`), and third-party AAR JNI libs (CameraX/ML Kit). Only the first class is fully owned by dala_dev runtime packaging; the second and third require actionable attribution.

## Goals / Non-Goals

**Goals:**
- Make Android OTP runtime validity enforce 16 KB alignment for the ERTS helper executables that dala_dev packages into APKs.
- Prevent stale/non-compliant cached Android OTP runtimes from being reused silently.
- Provide actionable diagnostics that identify the misaligned file and the responsible source/remediation path.
- Keep the 16 KB rule consistent across release scripts, runtime validation, and Android packaging.

**Non-Goals:**
- Rewriting or binary-patching third-party/vendor `.so` files shipped inside AARs.
- Changing iOS build/signing behavior.
- Guaranteeing that an arbitrary app-owned NIF is 16 KB-aligned (dala_dev can diagnose, but the app/build owns that artifact).
- Bumping OTP runtime hash solely for this change unless the runtime payload schema/identity actually changes.

## Decisions

### 1. Validate Android ERTS helper ELF alignment in `OtpDownloader` cache validation
- **Decision:** Extend OTP runtime validation for Android targets to check ELF `PT_LOAD` segment alignment (`p_align >= 16384`) for required helper executables under `erts-*/bin/` (`erl_child_setup`, `epmd`, `inet_gethost`) when present/required by packaging. A runtime failing this check is invalid.
- **Rationale:** This uses the existing cache invalidation seam (`valid_otp_dir?/2`) so stale caches are rejected automatically and `ensure/2` re-downloads/re-provisions. It also makes `mix dala.otp status/import` truthful.
- **Alternative considered:** Bump OTP hash/tag. Rejected as the primary mechanism because hash is a release identity knob; schema/validity check is the right invalidation mechanism and also catches locally imported/built bad runtimes.

### 2. Implement an Elixir ELF alignment checker for runtime use; keep Python checker for release scripts
- **Decision:** Add a small Elixir ELF reader (64-bit/32-bit little-endian, enough for PT_LOAD alignment) used by OTP validation and Android packaging diagnostics. Keep `scripts/release/check_android_16kb.py` as the release-script/checklist tool and optionally reuse its rule in docs/tests.
- **Rationale:** `dala_dev` runs as a Mix dependency on user machines where Python may not be in the expected form; validation must not depend on shelling out to a script path that may not be available. The ELF check is small and deterministic.
- **Alternative considered:** Shell out to `check_android_16kb.py`. Rejected for runtime validation because packaged-dependency path resolution and Python availability add failure modes.

### 3. Fail Android packaging with source-aware diagnostics before/when copying misaligned ERTS helpers
- **Decision:** When `ensure_jni_libs/3` (or an adjacent preflight) finds a misaligned ERTS helper in the selected OTP runtime, return an actionable error/diagnostic identifying the runtime path, ABI/target, file, and observed alignment, and point to `mix dala.otp build --target ...` or re-import/re-download of a fixed package.
- **Rationale:** The user-facing failure happens at build/package time today; making it explicit avoids producing a "successful" APK that later fails device compatibility checks.
- **Alternative considered:** Only warn. Rejected because it would preserve the broken outcome.

### 4. Add a diagnostic scan for packaged Android native libs with attribution
- **Decision:** Provide a reusable scan that inspects Android native libraries (e.g. `android/app/src/main/jniLibs/**/*.so` and/or APK/AAB contents when available) and classifies offenders:
  - OTP helpers copied by dala_dev -> OTP runtime remediation.
  - Dala Rust libs (`libdala_beam`, `libdala_nif`, other known Dala-owned names) -> rebuild with dala_dev/prebuild (should already be aligned).
  - Other libs -> report as app-owned/third-party dependency; suggest 16 KB linker flags or dependency upgrade.
- **Rationale:** The reported issue contains mixed ownership. Attribution prevents false fixes and gives users the next step for libs dala_dev cannot rebuild.
- **Alternative considered:** Only validate OTP helpers. Rejected as incomplete for diagnosis; still worth doing OTP validation as the hard gate for owned artifacts.

### 5. Treat cache invalidation as validity-rule change, not OTP hash change
- **Decision:** Do not rename the OTP hash for this behavior alone. Rely on invalidation via stricter `valid_otp_dir?/2` (and publish 16 KB-compliant assets for the supported release tag/process as an operational follow-up).
- **Rationale:** Matches AGENTS gotcha #4: schema/validity knob invalidates caches; hash is not the cache-invalidation knob.
- **Alternative considered:** New OTP hash. Possible if release artifacts must be versioned separately, but not required by code design.

## Risks / Trade-offs

- [Stricter validation rejects previously accepted Android caches] → Mitigation: error/status message explains 16 KB misalignment and gives exact re-provision commands (`mix dala.otp status/build/import/clear`).
- [Prebuilt OTP release assets may still be old] → Mitigation: mark runtime invalid and guide local rebuild/import; release follow-up must publish 16 KB-compliant Android tarballs.
- [ELF parsing edge cases / false negatives] → Mitigation: scope checker to ELF magic + PT_LOAD alignment (same rule as Python script), test with fixtures covering aligned/misaligned/32-bit/64-bit/non-ELF cases.
- [Scanning APK/AAB adds tooling dependency (`zip`/`unzip`/`aapt2`)] → Mitigation: prefer scanning `jniLibs`/build outputs directly; make APK/AAB scan optional/best-effort.
- [Third-party libs remain non-compliant] → Mitigation: diagnostic names the owning dependency class and required action (upgrade dependency / ask vendor / rebuild app NIF with 16 KB flags).

## Migration Plan

1. Land code + tests for validation/diagnostics.
2. Rebuild and publish 16 KB-compliant Android OTP runtime tarballs for supported Android targets.
3. Users with stale caches run `mix dala.otp status` (will show invalid) then `mix dala.otp clear --target android-arm64` / re-download or `mix dala.otp build --target android-arm64 --otp-source <otp>`.
4. For app-owned NIFs, add 16 KB linker flags in the app's Android Rust/Cargo NDK build. For third-party AAR libs, upgrade CameraX/ML Kit (or other dependency) to versions shipping 16 KB-aligned JNI libs.

Rollback: revert the stricter validation/diagnostic code; existing old runtimes become accepted again but the Android 16 KB compatibility bug returns.

## Open Questions

- Should `mix dala.doctor` also scan an existing Android APK/AAB for 16 KB alignment (best-effort), or is `jniLibs`/OTP-runtime validation sufficient for the first pass? (Deferrable: does not change the core validity contract or task ordering; can be a follow-up.)
