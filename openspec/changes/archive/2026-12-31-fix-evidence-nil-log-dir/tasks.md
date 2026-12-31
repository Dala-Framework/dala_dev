# Tasks

## 1. Evidence nil log_dir handling

- [x] 1.1 Update `DalaDev.Evidence.run/3` to treat an explicit `nil` `:log_dir` as absent and fall back to `Evidence.default_log_dir/0`; verify by running a focused test that calls `Evidence.run/3` with `log_dir: nil` and an injected `:exec` and asserts it returns a result (no crash) with a log path under the default log dir.
- [x] 1.2 Make `DalaDev.Evidence.prune_logs/2` a no-op when `log_dir` is `nil`/not a binary; verify by running a focused test that `Evidence.prune_logs(nil)` returns `:ok` and does not raise.
- [x] 1.3 Add regression tests in `test/dala_dev/evidence_test.exs` covering the nil-`log_dir` run path and `prune_logs/2` nil guard; verify with `mix test test/dala_dev/evidence_test.exs`.

## 2. Integration check

- [x] 2.1 Confirm the native-build call shape is covered by the fix (NativeBuild passes `log_dir: ctx.log_dir` which may be nil) and run the relevant test suite (`mix test test/dala_dev/evidence_test.exs` and any directly related native build tests if present) to ensure no regressions.
