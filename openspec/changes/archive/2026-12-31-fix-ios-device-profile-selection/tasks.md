# Tasks

## 1. Profile resolution selection and errors

- [x] 1.1 Add/adjust NativeBuild signing-resolution tests covering: multiple equivalent wildcard profiles (same app ID/team) auto-select deterministically (newest mtime, UUID tie-breaker) with warning; exact bundle-ID match still preferred over wildcard; meaningfully ambiguous candidates return an actionable error listing candidates and pin instructions. Verify by running the focused NativeBuild test(s) for profile resolution and seeing the new cases pass.
- [x] 1.2 Implement deterministic equivalent-profile auto-selection and improved ambiguity/warning messages in `DalaDev.NativeBuild` profile resolution (including pin instructions for `ios_profile_uuid` and the deploy CLI override). Verify by re-running the focused NativeBuild tests from 1.1 and confirming the reported "Multiple provisioning profiles match..." case is no longer a hard error when candidates are safely equivalent.

## 2. Explicit deploy-time profile override

- [x] 2.1 Add/adjust tests for deploy option parsing/plumbing so a `--ios-profile-uuid` override is accepted and takes precedence over `dala.exs` for the current run (including the case where config is absent/ambiguous). Verify by running the focused deploy/build-config tests and seeing the override case pass.
- [x] 2.2 Add `--ios-profile-uuid` to `mix dala.deploy` options/help text and pass the override into `DalaDev.NativeBuild.build_all/1` (merged into loaded config before signing resolution). Update any user-facing deploy docs/reference that list deploy flags. Verify by running the focused tests from 2.1 and confirming `mix help dala.deploy` shows the new flag.

## 3. Integration check

- [x] 3.1 Run the relevant test file(s) for NativeBuild and `mix dala.deploy` together and confirm no regressions in existing iOS signing/device-selection behavior. Verify with `mix test` for the touched test files passing.

## Workflow follow-up

- Apply the change after review by implementing these tasks in code (this proposal pass created planning artifacts only).
- Archive the change after the implementation is verified and review requirements are satisfied.
