# Tasks

## 1. Config, paths, and release helper seams

- [x] 1.1 Add direct unit tests for `DalaDev.Config.load_dala_config_from/1` (valid config, missing file/error path) in `test/dala_dev/config_test.exs` (or adjacent config test) and verify with `mix test test/dala_dev/config_test.exs --exclude integration.
- [x] 1.2 Add direct unit tests for `DalaDev.Paths.ios_sim_runtime_dir/1` and `DalaDev.Paths.project_uses_env_var_runtime?/1` covering default and overridden inputs, and verify with `mix test test/dala_dev/paths_test.exs --exclude integration.
- [x] 1.3 Add a direct unit test for `DalaDev.Release.Script.release_device_sh/0` asserting the script contains required build/signing steps and key safety markers, and verify with `mix test test/dala_dev/release/ios_script_test.exs` (or a new release script test) --exclude integration.

## 2. Deploy and hot-push deterministic seams

- [x] 2.1 Add direct unit tests for `DalaDev.HotPush.push_changed_detailed/2` (changed/unchanged/failed module reporting) using existing snapshot/push seams, and verify with `mix test test/dala_dev/hot_push_test.exs --exclude integration.
- [x] 2.2 Add unit tests for `DalaDev.Deploy.Beams` deterministic helpers (beam dir collection/counting behavior and crypto shim generation contract) with temp-dir fixtures and no device/toolchain dependency, and verify with `mix test test/dala_dev/deploy/beams_test.exs --exclude integration.
- [x] 2.3 Add unit tests for `DalaDev.Deploy.Dist` device-free logic (node/cookie/dist push failure handling) using injectable/local seams or safe process isolation, and verify with `mix test test/dala_dev/deploy/dist_test.exs --exclude integration.

## 3. Discovery, TUI, and wrapper seam coverage

- [x] 3.1 Add direct unit tests for `DalaDev.Tui.Devices.display_name/1` (and any adjacent uncovered TUI device formatting seam found in the same audit) and verify with `mix test test/dala_dev/tui/devices_test.exs --exclude integration.
- [x] 3.2 Add unit tests for `DalaDev.Discovery.IOS.Control` command construction/observable outcomes using injectable execution boundaries (no real `xcrun`/devices), adding a minimal optional seam only if required; verify with `mix test test/dala_dev/discovery/ios_control_test.exs --exclude integration.
- [x] 3.3 Add unit tests for uncovered `DalaDev.Release.build_ipa/1` orchestration boundaries (or its narrow testable seam) using injected dependencies/fixtures, and verify with `mix test test/dala_dev/release_test.exs --exclude integration.

## 4. Seam audit sweep and integration-gap closure

- [x] 4.1 Audit every public API seam listed in `AGENTS.md` against test files; for any additional uncovered seam not named above, add direct unit tests in the corresponding `test/dala_dev/**` or `test/mix/tasks/**` file and verify each added file with `mix test <file> --exclude integration.
- [x] 4.2 Add device-free unit tests for deterministic logic currently covered only indirectly or gated behind integration-tagged paths (focus on modules touched by the audit), using fixtures/mocks instead of real devices; verify with targeted `mix test` runs for the new/updated files using `--exclude integration.
- [x] 4.3 Run `mix test --exclude integration` and confirm the full suite passes with no new integration/device dependency; record any discovered production bug as a follow-up issue/note rather than expanding scope unless required for testability.
