# Tasks

## 1. Deploy preflight override

- [x] 1.1 Add `--skip-preflight` boolean option to `mix dala.deploy` (option parser/defaults/help text) and thread it through dry-run and normal execution paths; verify `mix help dala.deploy` (or task help output) shows the flag and default behavior is unchanged when omitted.
- [x] 1.2 Change preflight gating in `lib/mix/tasks/dala.deploy.ex` so preflight still runs and diagnostics are still collected/reported, but preflight errors abort only when the override is not set; when overridden emit a clear warning and mark override state in the deploy report/JSON (`preflight_overridden` or equivalent additive field); verify with unit/task tests covering: default abort on preflight error, override continues past preflight error, diagnostics preserved, and JSON includes override indicator.
- [x] 1.3 Update deploy docs/help references for the new flag and its risk (local recovery/diagnosis only; does not make incompatible runtimes compatible); verify the documented flag/behavior matches the implementation.

## 2. Verification

- [x] 2.1 Run the relevant dala_dev tests for deploy/doctor preflight paths and confirm they pass; verify the new tests fail before the change and pass after (or demonstrate failure mode by assertion) and record the command used.
