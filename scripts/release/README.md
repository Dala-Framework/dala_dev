# scripts/release

Runnable companions to [`build_release.md`](../../build_release.md). Each
script implements one stage of the release build; the markdown carries the
narrative, the scripts carry the imperative.

## Files

| Script | Mirrors `build_release.md` step | What it does |
|---|---|---|
| `_lib.sh` | — | Sourced helpers: env defaults, ERTS version detection, Elixir-stdlib bundler. |
| `xcompile_android.sh` | Step 2 (arm64) | Cross-compile OTP for Android arm64 (populates `/tmp/otp-android` and OTP source obj artifacts). |
| `xcompile_android_arm32.sh` | Step 2 (arm32) | Cross-compile OTP for Android arm32 (populates `/tmp/otp-android-arm32` and OTP source obj artifacts). |
| `xcompile_ios_sim.sh` | Step 3 | Cross-compile OTP for iOS arm64 simulator (populates `erts/aarch64-apple-iossimulator/` and `/tmp/otp-ios-sim`). |
| `xcompile_ios_device.sh` | Step 3b.0 | Cross-compile OTP for iOS arm64 device (populates `erts/aarch64-apple-ios/` and `/tmp/otp-ios-device`). |
| `tarball_ios_device.sh` | Step 3b | Stage + tar `otp-ios-device-<hash>.$OTP_ARCHIVE_EXT (default: .tar.lz)` (includes EPMD source for static-link). |
| `tarball_ios_sim.sh` | Step 3 | Stage + tar `otp-ios-sim-<hash>.$OTP_ARCHIVE_EXT (default: .tar.lz)`. |
| `tarball_android_arm64.sh` | Step 2 (arm64) | Stage + tar `otp-android-<hash>.$OTP_ARCHIVE_EXT (default: .tar.lz)`. |
| `tarball_android_arm32.sh` | Step 2 (arm32) | Stage + tar `otp-android-arm32-<hash>.$OTP_ARCHIVE_EXT (default: .tar.lz)`. |
| `publish.sh` | Step 4 | Upload (or replace) assets on the GitHub release. |

## Common environment

All scripts source `_lib.sh` and respect these env vars:

| Var | Default | Purpose |
|---|---|---|
| `OTP_SRC` | `~/code/otp` | OTP source checkout (used to read `erts/vsn.mk` and copy headers/libs). |
| `HASH` | auto from `git -C $OTP_SRC rev-parse --short HEAD` | Release tag hash, e.g. `73ba6e0f`. |
| `ERTS_VSN` | auto from `$OTP_SRC/erts/vsn.mk` | e.g. `16.3`. |
| `OUT_DIR` | `/tmp` | Where finished tarballs land. |
| `ELIXIR_LIB` | from `:code.lib_dir(:elixir)` | Host Elixir lib dir for stdlib bundling. |
| `DALA_OTP_ARCHIVE_EXT` / `OTP_ARCHIVE_EXT` | `tar.lz` | Archive format (`tar.lz` via `tarlz`, or `tar.gz` via `tar`). |

Per-script overrides (e.g. `OTP_RELEASE`, `ASN1RT_NIF_ARM32`)
are documented in each script's header.

## Typical full-release flow

```bash
cd ~/code/dala_dev/scripts/release

# Cross-compile OTP for each target (end-to-end local build from OTP source).
# Android requires NDK; iOS requires Xcode/iOS SDKs.
./xcompile_android.sh
./xcompile_android_arm32.sh
./xcompile_ios_sim.sh
./xcompile_ios_device.sh

# Package tarballs
./tarball_android_arm64.sh
./tarball_android_arm32.sh
./tarball_ios_sim.sh
./tarball_ios_device.sh

REPO=Dala-Framework/dala ./publish.sh   # canonical client download location
```

From a Dala app/project, the same end-to-end local build + cache install is available via:

```bash
mix dala.otp build --target android-arm64 --source ~/code/otp
mix dala.otp build --target android-arm32 --source ~/code/otp
mix dala.otp build --target ios-sim --source ~/code/otp
mix dala.otp build --target ios-device --source ~/code/otp
```

Add `--no-cache` to produce the tarball without extracting/installing it into `~/.dala/cache/`.

`publish.sh` defaults to `REPO=Dala-Framework/dala` (must match
`DalaDev.OtpDownloader.@base_url`). After upload it verifies each public
download URL resolves (HTTP 200/302).

Manual post-publish verification:

```bash
HASH=<hash>
REPO=Dala-Framework/dala
for a in otp-android-$HASH.${DALA_OTP_ARCHIVE_EXT:-tar.lz} otp-android-arm32-$HASH.${DALA_OTP_ARCHIVE_EXT:-tar.lz} otp-ios-sim-$HASH.${DALA_OTP_ARCHIVE_EXT:-tar.lz} otp-ios-device-$HASH.${DALA_OTP_ARCHIVE_EXT:-tar.lz}; do
  curl -sIL -o /dev/null -w "%{http_code} %{url_effective}\n"     "https://github.com/$REPO/releases/download/otp-$HASH/$a"
done
```

## Schema-bump-only re-upload

When you only need to refresh one tarball (e.g. iOS device gained EPMD source
without an OTP version change), just run that one script + `publish.sh`. The
publish script auto-detects which tarballs are present and only uploads those.
