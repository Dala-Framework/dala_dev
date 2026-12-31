# Tasks

## 1. Package release scripts with dala_dev

- [x] 1.1 Update `mix.exs` package configuration to include `scripts/release` files required for local OTP build/package workflows while preserving existing packaged files and excluding Python cache artifacts (`__pycache__`, `*.py[cod]`); verify with a unit test or `mix` package-file inspection that `scripts/release/*` (including `_lib.sh`, tarball/xcompile scripts, and `check_android_16kb.py`) are included and cache artifacts are excluded.
- [x] 1.2 Add/adjust documentation only if needed to reflect that local OTP build scripts are shipped with `dala_dev` (for example `README.md` or `scripts/release/README.md`); verify the documented command/path references match the packaged script location.

## 2. Resolve scripts from dependency installs

- [x] 2.1 Update `DalaDev.OtpDownloader` script-directory resolution to locate distributed release scripts when `dala_dev` is used as a dependency of another Mix project (while keeping explicit `--scripts-dir` highest priority and existing app-dir/CWD fallbacks); verify with unit tests covering explicit override, source-checkout/CWD fallback, and a dependency-style scripts location.
- [x] 2.2 Make missing-scripts failures actionable by reporting the expected/searched locations and existing remediation (`--scripts-dir`, local tarball/source checkout options); verify the error message test asserts the key remediation/location details.

## 3. Verification

- [x] 3.1 Run targeted tests for OTP downloader/package manifest/script-resolution changes (for example `mix test test/dala_dev/otp_downloader* test/mix/tasks/dala_otp*` or the specific new/updated test files) and confirm they pass.
