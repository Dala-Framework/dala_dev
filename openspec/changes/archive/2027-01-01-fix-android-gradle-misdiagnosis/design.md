# Design

## Context

See proposal.md — Why for the incident. Current mechanics that shape this fix:

- `DalaDev.NativeBuild.run_gradle/2` always invokes `gradlew <task> --no-daemon`. Gradle 8.2.1 prints the banner "To honour the JVM settings for this build a single-use Daemon process will be forked… https://docs.gradle.org/…" on **every** such run.
- `DalaDev.NativeBuild.FailureClassifier.classify_android/3` evaluates `sdk_problem?` → `java_problem?` → `rust_android_problem?` → `gradle_problem?` → `apk_install_problem?` → generic. `java_problem?/1` matches `(contains "gradle" and contains "jvm")` — the banner satisfies both, so any failing `--no-daemon` build becomes "Java/JDK is missing or incompatible". The `(contains "java_home" and contains "not")` clause is also loose ("not" is a common word).
- There is no branch for AAPT resource-linking failures, so `resource mipmap/ic_launcher … not found` fell through to the Java misfire.
- The Android build pipeline is a `with` chain in `build_android/1` (debug) and `build_android_release/1`: `ensure_otp` → `ensure_jni_libs` → `gradle_assemble`/`gradle_bundle_release` → install/push. A pre-flight slots in before the Gradle step.
- `DalaDev.Doctor.check_project/1` renders the Project section (`mix dala.doctor`).
- Icon machinery already exists: `DalaDev.IconGenerator` knows the mipmap buckets and writes placeholder/custom icons; `mix dala.install` writes placeholder icons when `mipmap-mdpi/ic_launcher.png` is absent; dala_new templates ship `mipmap-*/ic_launcher.png`. The gap is projects scaffolded before those existed (e.g. `test_proj/examples/rich_ui_gallery`) — nothing validates or regenerates their icons at deploy time.

## Goals / Non-Goals

**Goals:**
- Failure reports name the actual cause; the daemon banner can never produce a Java diagnosis; genuine JDK failures still do.
- AAPT resource-linking failures get a dedicated classification: summary names the missing resource, remediation is icon-aware.
- Missing launcher icons are caught before Gradle runs (fail fast in deploy; `!` warning in doctor).
- Every new behavior is test-first per dala_dev's TDD rule.

**Non-Goals:**
- No classifier rewrite or fuzzy-matching engine — tighten one predicate, add one branch.
- Deploy does not auto-generate icons — mutating project scaffolding is `mix dala.icon` / `mix dala.install` territory; deploy only diagnoses.
- No general Android resource validation beyond launcher icons (the observed failure mode).
- No dala_new changes (templates verified correct).
- Not tightening other loose predicates (e.g. sdk `license`+`android`) — out of scope for this incident.

## Decisions

### 1. Tighten `java_problem?/1` in place

- Delete the `contains "gradle" and contains "jvm"` clause — it matches a banner, not an error.
- Replace `contains "java_home" and contains "not"` with explicit failure phrasings: `"java_home" + "not set"`, `"java_home" + "does not point"`, `"error: java_home"`, `"invalid java home"`.
- Keep the precise signatures: `"unsupported class file major version"`, `"could not determine java version"`, `"no java runtime"`, `"requires java"`.
- Alternative considered: infer cause from Gradle exit codes — rejected; exit codes aren't granular enough.

### 2. New resource-linking branch, ordered before the generic Gradle branch

- `resource_linking_problem?/1` matches `"android resource linking failed"` or `"aapt: error"` (both downcased).
- Extract the resource name from the AAPT line with a regex over `resource (\S+)`, trimming the `(aka package:…) ` suffix; fall back to a nameless summary if extraction fails (future AGP wording changes).
- Remediation: when the resource starts with `mipmap/ic_launcher`, suggest `mix dala.icon` (custom icon) or `mix dala.install` (placeholder); otherwise "add the missing `<resource>` under android/app/src/main/res/". Both include the rerun hint already produced by `rerun_command/2`.
- `detail` = the AAPT error line; `data = %{cause: "resource_linking", resource: name}`.
- Placement: after the rust branch (rust failures also appear inside Gradle output and have their own remediation), before `gradle_problem?/1` so specific beats generic. With `java_problem?` tightened there is no overlap with the Java branch.

### 3. Pre-flight via `DalaDev.IconGenerator.missing_launcher_icons/1`

- One public function, owned by the icon domain, consumed by two callers (NativeBuild, Doctor) — no new module for a single predicate.
- Parse `android/app/src/main/AndroidManifest.xml` for `android:icon="…"` and `android:roundIcon="…"`. For each `@mipmap/<name>` reference, the resource resolves if any file matches `res/mipmap*` + `<name>.*` — this covers dpi buckets and the `mipmap-anydpi-v26/<name>.xml` adaptive icon that `mix dala.install` writes. No manifest or no icon attribute → no result (skip).
- `DalaDev.NativeBuild` wires `ensure_launcher_icons/1` into both `with` chains before the Gradle step: on gap → error diagnostic `build.android.launcher_icon` naming the missing reference, remediation = `mix dala.icon` / `mix dala.install`, no Gradle invocation.
- Fail-fast chosen over auto-generate: deploy must not silently mutate project resources, and `mix dala.icon` already exists as the explicit fix path.

### 4. Doctor warning

- `check_project/1` gains a launcher-icon check using the same `missing_launcher_icons/1`, rendered at `!` (warning) severity: `launcher icon — @mipmap/ic_launcher referenced in manifest but missing (run mix dala.icon)`.

### 5. Tests (TDD, in `dala_dev`)

- `failure_classifier_test.exs`: regression fixtures — (a) the incident log shape (daemon banner + AAPT `resource mipmap/ic_launcher … not found`) asserts `cause == "resource_linking"`, summary names `mipmap/ic_launcher`, remediation mentions `dala.icon`, and not Java; (b) banner + an unrelated failure is not Java; (c) real JDK error strings still classify `cause == "java"`; (d) explicit `java_home … not set` phrasings classify as Java; (e) non-icon AAPT resource gets the generic add-resource remediation.
- NativeBuild: `ensure_launcher_icons/1` unit tests over fixture trees (missing mipmap dirs → error; anydpi-v26 XML present → pass; no manifest attr → pass).
- Doctor: fixture project without icons renders the `!` warning; with icons renders none.

### 6. Repo breadth (AGENTS.md rule 5)

- dala_dev: all code + tests + this OpenSpec change (it lives in dala_dev's own `openspec/` root, targeting the `native-build-diagnostics` and `environment-doctor` capabilities).
- dala_new: no change (templates verified).
- dala: `common_fixes.md` entry documenting the false positive and the real mipmap failure (doc only — the dala repo's umbrella `android-native-build` spec is not modified by this change).
- Apply-phase unblock for `test_proj/examples/rich_ui_gallery`: run `mix dala.icon` there (placeholder icons), then rerun `mix dala.deploy --native`.

## Risks / Trade-offs

- [Tightened Java patterns miss a novel JDK phrasing] → generic Gradle classification still points at the log; keep the signature list broad (all Gradle JVM-launch failures say "requires java" / "no java runtime" / "java version").
- [AAPT regex fails on future AGP output] → fall back to a nameless "Android resource linking failed" summary; remediation still references the log line.
- [Pre-flight false positive for adaptive icons] → resolution accepts any `res/mipmap*` backing file including `mipmap-anydpi-v26/<name>.xml`; test covers it.
- [Doctor noise for intentionally icon-less projects] → such projects also drop the manifest `android:icon` attribute, which skips the check; a manifest that references a missing icon warrants the warning.
- [Only launcher icons validated, other resources still discovered late by AAPT] → accepted; the classifier now reports them correctly, and generalizing the pre-flight is a separate change.

## Migration Plan

Dev tooling only, no data or protocol changes. Ship dala_dev; behavior is additive (new failure modes surface earlier and more accurately). Rollback = revert the dala_dev commit; no persisted state involved.
