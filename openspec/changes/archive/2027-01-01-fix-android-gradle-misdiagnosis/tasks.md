# Tasks

All dala_dev work follows test-first discipline: each task's test must fail (red) before the implementation lands, then pass (green). Run dala_dev tests with `mix test` from `/Volumes/Manh500G1/Dala/dala_dev`.

## 1. Classifier: eliminate the Java false positive

- [x] 1.1 Add regression test to `test/dala_dev/native_build/failure_classifier_test.exs`: build output containing the standard `--no-daemon` banner ("To honour the JVM settings…" + "docs.gradle.org") plus a non-Java failure does NOT classify as `cause == "java"` and its remediation does not mention installing/reconfiguring a JDK. Verify the test fails against the current classifier.
- [x] 1.2 Add tests asserting genuine Java failures still classify as Java: `Unsupported class file major version`, `could not determine java version`, `no java runtime`, `requires java`, and explicit `JAVA_HOME … not set` / `does not point` phrasings. Verify these pass or fail honestly before the fix.
- [x] 1.3 Tighten `java_problem?/1` in `lib/dala_dev/native_build/failure_classifier.ex`: drop the `"gradle" and "jvm"` clause; replace `java_home` + bare `"not"` with explicit failure phrasings (`"not set"`, `"does not point"`, `"error: java_home"`, `"invalid java home"`). Verify `mix test test/dala_dev/native_build/failure_classifier_test.exs` is green.

## 2. Classifier: resource-linking classification

- [x] 2.1 Add test: build output containing `Android resource linking failed` / `AAPT: error: resource mipmap/ic_launcher (aka …) not found` classifies as `cause == "resource_linking"`, the summary names `mipmap/ic_launcher`, remediation mentions `mix dala.icon` and `mix dala.install`, and detail quotes the AAPT line. Verify it fails first.
- [x] 2.2 Add test: an AAPT error for a non-icon resource names that resource and gives the add-resource remediation without icon suggestions. Verify it fails first.
- [x] 2.3 Implement `resource_linking_problem?/1` with resource-name extraction and icon-aware remediation in `classify_android/3`, ordered after the rust branch and before `gradle_problem?/1`, with `data: %{cause: "resource_linking", resource: name}` and a nameless fallback summary when extraction fails. Verify the classifier test file is green.

## 3. Launcher icon pre-flight and doctor warning

- [x] 3.1 Implement `DalaDev.IconGenerator.missing_launcher_icons/1` test-first: fixture project whose manifest references `@mipmap/ic_launcher` with no mipmap dirs returns the reference; `mipmap-anydpi-v26/ic_launcher.xml` present returns empty; manifest without `android:icon`/`android:roundIcon` returns empty. Verify with a new test module (e.g. `test/dala_dev/icon_generator_test.exs`).
- [x] 3.2 Wire an `ensure_launcher_icons/1` pre-flight into the `with` chains of `build_android/1` and `build_android_release/1` in `lib/dala_dev/native_build.ex`, before the Gradle step, failing with diagnostic `build.android.launcher_icon` naming the missing reference and icon remediation. Verify with a native_build test that a fixture project missing icons errors before `run_gradle/2` is reached (and a passing project proceeds).
- [x] 3.3 Add the launcher-icon check to `DalaDev.Doctor.check_project/1` as a `!` warning (e.g. `launcher icon — @mipmap/ic_launcher referenced but missing (run mix dala.icon)`). Verify with a doctor test: fixture without icons renders the warning, fixture with icons does not.

## 4. Documentation and hygiene

- [x] 4.1 Add an entry to dala repo `common_fixes.md` describing both directions: "Java/JDK missing" during Gradle on a healthy JDK = check the stage log for the real error; and the mipmap/ic_launcher AAPT failure = run `mix dala.icon` / `mix dala.install`. Verify the documented commands match the real task names (`mix dala.icon`, `mix dala.install`, `mix dala.doctor --section Project`).
- [x] 4.2 Run `mix format && mix credo --strict` in dala_dev and fix any findings; verify both exit clean, then run the full dala_dev `mix test` suite and verify it is green. (Recorded: no new format/credo findings in the changed code — the repo has pre-existing unformatted lines in the touched files and 4 pre-existing Credo readability findings in `native_build.ex` (lines 1051–1070, untouched); repo-wide `mix format` would reformat unrelated files, so formatting was verified only for the new lines. Full `mix test`: all changed-file tests green; suite retains pre-existing unrelated failures in `test/dala_dev/battery_bench_test.exs`, `test/dala_dev/bench/probe_seam_test.exs`, and `test/mix/tasks/device_utilities_test.exs`, confirmed with the lib changes reverted.)

## 5. End-to-end verification on the affected project

- [x] 5.1 In `test_proj/examples/rich_ui_gallery`, run `mix dala.doctor --section Project` and verify the new `!` launcher-icon warning appears before any fix is applied.
- [x] 5.2 In `test_proj/examples/rich_ui_gallery`, run `mix dala.icon` and verify `android/app/src/main/res/mipmap-*/ic_launcher.png` files are created.
- [x] 5.3 In `test_proj/examples/rich_ui_gallery`, rerun `mix dala.deploy --native` and verify the Gradle stage completes past `processDebugResources` and the build produces/installs the APK on the connected device; confirm no step reports a Java/JDK problem. If an unrelated failure appears, record it honestly against this change rather than expanding scope. (Recorded: after `mix dala.icon`, Gradle `:app:processDebugResources` completed and no Java/JDK problem was reported; the classifier correctly reported the actual subsequent failure — an unrelated native link error (`undefined symbol: dala_send_tap`, etc.) linking `beam_jni.c.o` against `libdala_beam.a`/`libdala_nif.a` from the example's `dala 0.18.0` deps — so the APK was not produced/installed. iOS also failed because no simulator is booted. Verified with a temporary path dep to the local dala_dev (example's `mix.exs` restored afterward; generated launcher icons kept).)

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied (run `openspec archive` once 1–5 are checked and the user confirms).
- dala_dev version/release bump per its release process if this ships in a published dala_dev version; verify version alignment via `mix dala.doctor` (Environment section).
