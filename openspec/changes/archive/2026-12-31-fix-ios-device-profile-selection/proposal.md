# Proposal

## Why

`mix dala.deploy --native` fails for a physical iOS device when more than one provisioning profile matches the app bundle ID (for example, multiple wildcard profiles for the same team). The build already detects the condition, but it stops with an error even when the candidates are effectively equivalent, forcing manual `dala.exs` edits; the workaround is also not exposed as a CLI override for a one-off deploy.

## What Changes

- Make physical-device iOS provisioning profile resolution auto-select a profile when multiple candidates are safely equivalent (same app ID and team after the existing exact-vs-wildcard preference), choosing the newest profile by file modification time and emitting a warning that shows the selected profile and how to pin it.
- Keep a hard error when candidates remain meaningfully ambiguous (different app IDs/teams or no safe single choice), with actionable guidance that includes the matching profiles and the pinning options.
- Support an explicit physical-device profile override for deploys (config `ios_profile_uuid` remains supported; add a CLI escape hatch for one-off runs) so users can pin a specific profile without editing `dala.exs`.
- Add/adjust tests for profile-resolution selection, ambiguity errors, and config/CLI override handling.

## Capabilities

### New Capabilities
- `ios-physical-build-signing`: Resolve Apple Development signing identity and provisioning profile for physical iOS device builds, including safe auto-selection, explicit overrides, and actionable ambiguity errors.

### Modified Capabilities
<!-- None. No existing OpenSpec spec covers iOS physical-build signing/profile resolution. -->

## Impact

- Affected code: `lib/dala_dev/native_build.ex` (profile resolution/selection and signing-config resolution), `lib/dala_dev/build/config.ex` or deploy option plumbing as needed for CLI override, `lib/mix/tasks/dala.deploy.ex` (new flag/option pass-through), and related tests under `test/`.
- User-facing behavior: physical-device `mix dala.deploy --native` becomes resilient to duplicate/equivalent provisioning profiles; error messages and docs/help text change for the new override.
- No dependency or API-breaking changes expected. Release/distribution signing (`DalaDev.Release.Signing`) has similar matching logic but is out of scope for this reported dev-build failure unless implementation reveals shared code that should be kept consistent.
