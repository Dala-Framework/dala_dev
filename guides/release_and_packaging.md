# Release and Packaging Guide

## Purpose

Build, sign, and publish Dala apps for iOS and Android.

## Prerequisites

**General**
- `dala_dev` configured in the project
- Valid `dala.exs`
- Icons/features configured as needed (`mix dala.icon`, `mix dala.enable`)

**iOS (macOS)**
- Apple Developer account
- Xcode + command line tools
- Provisioning profile/certificate (or use `mix dala.provision`)

**Android**
- Android SDK (API 21+)
- Keystore for signing

**OTP runtimes**
- Usually downloaded automatically on first build.
- Check cache: `mix dala.cache show`
- Manual/custom OTP builds: see [../build_release.md](../build_release.md).

## Build / package / publish

### iOS (.ipa → TestFlight/App Store)

```bash
# Provisioning (first time / when profiles change)
mix dala.provision              # development
mix dala.provision --distribution

# Build signed release
mix dala.release

# Upload to App Store Connect / TestFlight
mix dala.publish
```

Notes:
- Ensure `bundle_id` in `dala.exs` matches your App ID.
- For TestFlight, configure API key/team metadata in `dala.exs` as required by your setup.
- `mix dala.publish` may appear slow during upload; wait for `altool` to finish.

### Android (.aab → Google Play)

```bash
# Build signed Android App Bundle
mix dala.release.android

# Upload
mix dala.publish.android
# or: mix dala.publish.android --track internal
```

Configure signing in `dala.exs` (keystore path/aliases). Generate a keystore if needed:

```bash
keytool -genkey -v -keystore my-release-key.keystore \
  -alias my-key-alias -keyalg RSA -keysize 2048 -validity 10000
```

### Artifacts

Typical outputs:
- iOS: `_build/dala_release/ios/*.ipa` (or Xcode build output, depending on flow)
- Android: `android/app/build/outputs/` (`.aab`/`.apk`)

## Common issues

- **No iOS provisioning profile / signing errors:** run `mix dala.provision` (or `--distribution`), confirm bundle ID/team, then retry. Use xcodebuild diagnostics from the failed run.
- **Android keystore not found:** verify keystore path and `dala.exs` signing config.
- **OTP runtime missing/invalid:** `mix dala.cache show`, then rebuild; clear cache only if needed.
- **xcodebuild/App Store upload auth issues:** confirm App ID/profile/team and App Store Connect API key setup.
- **Android build tools mismatch:** update Android build tools / config.

For detailed command flags, use `mix help dala.release`, `mix help dala.release.android`, `mix help dala.publish`, `mix help dala.publish.android`.
For manual OTP cross-compilation details, see [../build_release.md](../build_release.md).
