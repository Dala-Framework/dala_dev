# Proposal

## Why

`mix dala.deploy --native` failed on an Android project with `Gradle assembleDebug: Java/JDK is missing or incompatible`, even though `mix dala.doctor` confirmed a working OpenJDK 17 and `JAVA_HOME`. The diagnosis was wrong: the real failure (visible in the stage log) was `AAPT: error: resource mipmap/ic_launcher not found` — the project's `res/` has no mipmap directories. Every `gradlew <task> --no-daemon` run prints the standard banner "To honour the JVM settings for this build a single-use Daemon process will be forked … docs.gradle.org…", and `DalaDev.NativeBuild.FailureClassifier.java_problem?/1` treats any output containing both "gradle" and "jvm" as a Java problem — so **every** failing `--no-daemon` Gradle build is misclassified, sending users to reinstall a JDK that is fine while hiding the actual error.

## What Changes

- Tighten `java_problem?/1` in `DalaDev.NativeBuild.FailureClassifier`: drop the `"gradle" and "jvm"` clause (it matches the universal daemon banner, not a Java error) and require explicit `java_home` failure phrasing instead of the bare word "not". Precise JDK signatures (`unsupported class file major version`, `could not determine java version`, `no java runtime`, `requires java`) keep classifying as Java.
- Add a resource-linking classification branch (checked before the generic Gradle branch): output containing `Android resource linking failed` / `AAPT: error: resource … not found` is classified as a missing-resource failure whose summary names the missing resource (e.g. `mipmap/ic_launcher`) and whose remediation points to `mix dala.icon` / `mix dala.install` for launcher icons (or adding the resource generally).
- Add a launcher-icon pre-flight to the Android build pipeline (`DalaDev.NativeBuild` debug and release `with` chains, before `gradle_assemble`/`gradle_bundle_release`): if the manifest's `android:icon`/`android:roundIcon` resource has no backing file under `android/app/src/main/res/`, fail fast with an actionable diagnostic instead of burning a multi-minute Gradle/CMake build to discover it.
- Surface the same check in `mix dala.doctor` (`DalaDev.Doctor.check_project/1`) as a `!` warning so projects scaffolded before dala_new shipped template icons are caught before deploy.
- Unblock the affected example project (rich_ui_gallery) by generating launcher icons with `mix dala.icon`.
- No dala_new template changes: templates already ship `mipmap-*/ic_launcher.png` (verified).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `native-build-diagnostics`: Adds requirements for (1) Gradle build failures being classified by their actual cause — the standard `--no-daemon` daemon banner must not produce a Java/JDK diagnosis, while genuine JDK failures must still be classified as Java; (2) AAPT resource-linking failures reporting the missing resource with icon-aware remediation; (3) launcher icon resources being validated before the Gradle build runs, failing fast with an actionable diagnostic instead of burning a multi-minute Gradle/CMake build.
- `environment-doctor`: Adds a requirement for `mix dala.doctor` reporting a non-fatal warning when a project's manifest launcher icon resource has no backing resource file.

## Impact

- **dala_dev** (primary):
  - `lib/dala_dev/native_build/failure_classifier.ex` — tighten `java_problem?/1`, add resource-linking branch with summary/remediation/detail.
  - `lib/dala_dev/native_build.ex` — launcher-icon pre-flight step in `build_android/1` and `build_android_release/1` `with` chains, before the Gradle stage.
  - `lib/dala_dev/doctor.ex` — launcher-icon presence check in `check_project/1` (Project section, warning severity).
  - Tests: `test/dala_dev/native_build/failure_classifier_test.exs` (regression fixture from the incident log), native-build pre-flight test, doctor test — TDD is mandatory in dala_dev.
  - This OpenSpec change lives in dala_dev's own `openspec/` root, targeting its `native-build-diagnostics` and `environment-doctor` capabilities.
- **dala** repo: `common_fixes.md` entry for the "Java/JDK missing" false positive (doc only; no dala spec changes — the umbrella `android-native-build` spec in the dala repo is untouched by this move).
- **dala_new**: no changes (templates already include mipmap icons).
- **User projects**: existing projects scaffolded before template icons shipped (e.g. `test_proj/examples/rich_ui_gallery`) become buildable again by running `mix dala.icon`; deploy now fails fast with the correct remediation instead of a wrong JDK message.
- **Compatibility**: no wire/protocol/API changes; pure diagnostics-and-validation behavior within `mix dala.deploy --native`, `mix dala.icon`, and `mix dala.doctor`.
