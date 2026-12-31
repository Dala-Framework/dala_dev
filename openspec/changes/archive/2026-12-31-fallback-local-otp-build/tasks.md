# Tasks

## 1. OTP downloader fallback control and local tarball provisioning

- [x] 1.1 Add a local-build fallback control to `DalaDev.OtpDownloader` (enabled by default; explicit env/config opt-out) and route download failures through a local-provisioning fallback path when enabled; verify with tests that download success/cache hit does not invoke fallback, and disabled fallback preserves the original download error.
- [x] 1.2 Implement local tarball discovery/extraction for all prebuilt targets into the normal OTP cache location (`DALA_CACHE_DIR`/default cache name); verify with tests that a locally available tarball is extracted to the expected cache dir and accepted by `valid_otp_dir?/2`.

## 2. Local build script provisioning per target

- [x] 2.1 Implement per-target local build provisioning that invokes the repo `scripts/release/*` workflow (android arm64/arm32, ios-sim, ios-device including xcompile when required) with OTP-source/output/hash env wiring; verify with tests (injected command runner) that each target selects the expected script/command and env.
- [x] 2.2 Return actionable combined diagnostics when local fallback cannot run or fails (include original download failure plus missing-prerequisite/failure detail and remediation such as `DALA_OTP_SOURCE`, required install dirs/toolchains, or disabling fallback); verify with tests covering missing script/source, command failure, and disabled fallback cases.

## 3. Native build integration

- [x] 3.1 Update `DalaDev.NativeBuild` OTP-preparation failure remediation/details to surface local-fallback guidance when download+local provisioning fails; verify with focused native build tests asserting the diagnostic includes the download/local-build context and actionable remediation.

## 4. Integration verification

- [x] 4.1 Run relevant test suites (at minimum `mix test test/dala_dev/otp_downloader_test.exs` if present or new tests created for this change, plus affected native build tests) and confirm all pass.
