# Design

## Context

`DalaDev.OtpDownloader.resolve_scripts_dir/1` currently resolves local OTP build scripts from `--scripts-dir`, then `Application.app_dir(:dala_dev, "scripts/release")`, then `File.cwd!()/scripts/release`. When `dala_dev` is used as a dependency of another Mix project, the release scripts are not present in the compiled app dir and CWD points to the consumer project, so the build fails before prerequisite checks run. The Hex package definition in `mix.exs` also uses default package files and does not include `scripts/release`, so dependency installs do not receive the scripts. See proposal.md for motivation.

## Goals / Non-Goals

**Goals:**
- Make `mix dala.otp build` able to locate release scripts when `dala_dev` is consumed as a dependency.
- Ship the required release scripts with `dala_dev` packages while excluding generated Python cache files.
- Preserve existing explicit override and source-checkout workflows.

**Non-Goals:**
- Changing OTP build prerequisites, OTP source layout, or tarball/build outputs.
- Redesigning OTP runtime download/import behavior beyond script discovery/distribution needed for local build.
- Supporting arbitrary non-`scripts/release` script layouts.

## Decisions

- **Ship `scripts/release` in package files, with explicit exclusions.**
  Rationale: the user-requested fix is that scripts must be distributed so users can build locally; packaging makes scripts available in dependency installs (`deps/dala_dev/scripts/release`). The package manifest will include the needed release scripts and keep bytecode/cache artifacts excluded (`__pycache__`, `*.py[cod]`) so junk is not shipped.
  Alternative considered: only improve runtime path resolution. Rejected as insufficient for Hex-installed deps because the scripts would still be absent.

- **Resolve scripts from dependency/source locations in addition to existing locations.**
  Rationale: robust resolution covers path deps, source checkouts, and packaged deps. The lookup should keep precedence clear: explicit `--scripts-dir` first, then existing app-dir/CWD fallbacks, then dependency/source-root candidates (such as the `dala_dev` dep path when running under Mix and the current project's `deps/dala_dev` source tree). This fixes the reported case without breaking existing workflows.
  Alternative considered: only add `deps/dala_dev/scripts/release`. Rejected because it misses path-dep/custom-deps-path cases.

- **Keep failure diagnostics actionable.**
  Rationale: when scripts are still unavailable, the error should name searched/expected locations and continue to mention `--scripts-dir` and local-tarball/source-checkout remediation.

## Risks / Trade-offs

- [Package size increases slightly] → Limit packaged content to the release script directory needed by OTP build workflows and exclude caches.
- [Search order picks an unexpected script copy] → Preserve explicit `--scripts-dir` as highest-priority override and keep existing locations before broad fallbacks.
- [Packaged scripts may be missing a required file later] → Add/adjust tests around package manifest expectations and script discovery from a dependency-style path.

## Open Questions

- None.
