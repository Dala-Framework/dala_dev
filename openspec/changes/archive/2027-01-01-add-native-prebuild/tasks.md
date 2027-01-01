# Tasks

## 1. Prebuild orchestration and command

- [x] 1.1 Add a reusable native prebuild orchestration API (per-artifact results, platform/target selection, Android Dala Rust static library provider using `DalaDev.NativeBuild.AndroidRust.ensure/2`) and verify unit tests cover missing-artifact build, already-present no-op, and missing-prerequisite actionable failure.
- [x] 1.2 Add `mix dala.prebuild` as a thin CLI over the orchestration API (supports `--android`/platform selection and consistent output modes) and verify Mix task tests cover built/no-op/failure paths and non-zero exit on failure.

## 2. Build and native deploy integration

- [x] 2.1 Run the canonical prebuild step in `mix dala.build` before native preflight/build for selected Android targets so auto-fixable missing Android Rust libs are prepared, and verify build task tests cover the reported preflight-failure case plus prebuild-failure diagnostics.
- [x] 2.2 Run the same canonical prebuild step in `mix dala.deploy --native` before native build, and verify deploy tests cover prebuild invocation and stop-on-prebuild-failure behavior.

## 3. Install, doctor remediation, and docs

- [x] 3.1 Run native prebuild during `mix dala.install` after project configuration/OTP setup (warn and continue when prerequisites are unavailable; fail on actual prebuild build failure) and verify install task tests cover prepared, warning, and build-failure outcomes.
- [x] 3.2 Update Android Rust readiness/doctor remediation to point to `mix dala.prebuild` while keeping doctor read-only, and verify doctor/readiness tests assert the remediation includes `mix dala.prebuild`.
- [x] 3.3 Update command documentation/references (at minimum `README.md`, `guides/dala_commands.md`, and `AGENTS.md` command lists as applicable) to document `mix dala.prebuild` and verify the documented command/flags match the implementation.
