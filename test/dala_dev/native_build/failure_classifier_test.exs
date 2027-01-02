defmodule DalaDev.NativeBuild.FailureClassifierTest do
  use ExUnit.Case, async: true

  alias DalaDev.Evidence.Result
  alias DalaDev.NativeBuild.FailureClassifier

  defp result(output, opts \\ []) do
    %Result{
      command: Keyword.get(opts, :command, "bash"),
      args: Keyword.get(opts, :args, ["-lc", "gradle"]),
      display: Keyword.get(opts, :display, "gradle"),
      exit_code: Keyword.get(opts, :exit_code, 1),
      ok: false,
      output: output,
      excerpt: output,
      log_path: nil,
      error: :exit_status,
      duration_ms: 1,
      stage: Keyword.get(opts, :stage, :gradle)
    }
  end

  test "classifies missing libdala_beam.a as rust android build issue" do
    output = """
    > Task :app:buildCMakeDebug[arm64-v8a] FAILED
    ninja: error: '/tmp/deps/dala/target/aarch64-linux-android/release/libdala_beam.a', needed by 'libsecondapp.so', missing and no known rule to make it
    """

    classified =
      FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

    assert classified.data.cause == "rust_android"
    assert classified.summary =~ "libdala_beam.a"
    assert Enum.any?(classified.remediation, &(&1 =~ "rustup target add"))

    assert Enum.any?(
             classified.remediation,
             &(&1 =~
                 "CARGO_TARGET_DIR=target cargo build --manifest-path android/jni/rust/Cargo.toml")
           )

    assert classified.detail =~ "aarch64-linux-android/release/libdala_beam.a"
  end

  test "classifies missing libdala_nif.a as rust android build issue with nif-specific remediation" do
    output = """
    > Task :app:buildCMakeDebug[arm64-v8a] FAILED
    ninja: error: '/tmp/deps/dala/target/aarch64-linux-android/release/libdala_nif.a', needed by 'libhello.so', missing and no known rule to make it
    """

    classified =
      FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

    assert classified.data.cause == "rust_android"
    assert classified.summary =~ "libdala_nif.a"
    assert Enum.any?(classified.remediation, &(&1 =~ "mix dala.prebuild --android"))
    assert Enum.any?(classified.remediation, &(&1 =~ "native/dala_nif/Cargo.toml"))
    refute Enum.any?(classified.remediation, &(&1 =~ "build_android.sh"))
    assert classified.detail =~ "libdala_nif.a"
  end

  test "classifies Dala CMake cargo target hint as rust android build issue" do
    output = """
    CMake Error: Dala Android build: failed to build dala_beam for aarch64-linux-android (ABI arm64-v8a).
    Fix: install the Rust Android target with `rustup target add aarch64-linux-android` and verify Android NDK/OpenJDK setup.
    """

    classified =
      FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

    assert classified.data.cause == "rust_android"
    assert Enum.any?(classified.remediation, &(&1 =~ "rustup target add aarch64-linux-android"))
  end

  test "classifies missing cargo as rust android prerequisite issue" do
    output = "Dala Android build: cargo not found. Install Rust (https://rustup.rs)"

    classified =
      FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

    assert classified.data.cause == "rust_android"
    assert classified.summary =~ "cargo"
  end

  describe "Java/JDK misdiagnosis regression" do
    @no_daemon_banner """
    To honour the JVM settings for this build a single-use Daemon process will be forked. See https://docs.gradle.org/8.2.1/userguide/gradle_daemon.html.
    Daemon will be stopped at the end of the build
    """

    test "the standard --no-daemon banner plus a non-Java failure is not classified as java" do
      output =
        @no_daemon_banner <>
          """
          FAILURE: Build failed with an exception.

          * What went wrong:
          Execution failed for task ':app:compileDebugKotlin'.
          > Compilation error in Foo.kt:5:1
          """

      classified =
        FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

      refute classified.data.cause == "java"
      assert classified.data.cause == "gradle"
      refute Enum.any?(classified.remediation, &(String.downcase(&1) =~ "jdk"))
      refute Enum.any?(classified.remediation, &(String.downcase(&1) =~ "java_home"))
    end

    test "genuine Java failures still classify as java" do
      outputs = [
        "error: Unsupported class file major version 65",
        "Could not determine java version from '21.0.1'.",
        "no java runtime present, requesting install",
        "Android Gradle Plugin requires Java 17 to run. Your current Java version is 11.",
        "ERROR: JAVA_HOME is not set and no 'java' command could be found in your PATH.",
        "ERROR: JAVA_HOME does not point to a valid Java home",
        "error: java_home is missing or misconfigured",
        "invalid java home: /opt/java"
      ]

      for output <- outputs do
        classified =
          FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

        assert classified.data.cause == "java",
               "expected java classification for: #{output}"

        assert Enum.any?(classified.remediation, &(&1 =~ "JDK")),
               "expected JDK remediation for: #{output}"
      end
    end
  end

  describe "Android resource linking failures" do
    test "classifies a missing launcher icon resource with icon remediation" do
      output = """
      > Task :app:processDebugResources FAILED

      FAILURE: Build failed with an exception.

      * What went wrong:
      Execution failed for task ':app:processDebugResources'.
      > A failure occurred while executing com.android.build.gradle.internal.tasks.ResourceLinkingException
         > Android resource linking failed
           AndroidManifest.xml:45: error: resource mipmap/ic_launcher (aka com.example.app:mipmap/ic_launcher) not found.
      """

      classified =
        FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

      assert classified.data.cause == "resource_linking"
      assert classified.data.resource == "mipmap/ic_launcher"
      assert classified.summary =~ "mipmap/ic_launcher"
      assert Enum.any?(classified.remediation, &(&1 =~ "mix dala.icon"))
      assert Enum.any?(classified.remediation, &(&1 =~ "mix dala.install"))
      assert classified.detail =~ "resource mipmap/ic_launcher"
    end

    test "classifies a missing non-icon resource with add-resource remediation" do
      output = """
      Android resource linking failed
      error: resource drawable/banner_bg (aka com.example.app:drawable/banner_bg) not found.
      """

      classified =
        FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

      assert classified.data.cause == "resource_linking"
      assert classified.data.resource == "drawable/banner_bg"
      assert classified.summary =~ "drawable/banner_bg"

      assert Enum.any?(
               classified.remediation,
               &(&1 =~ "drawable/banner_bg" and &1 =~ "android/app/src/main/res")
             )

      refute Enum.any?(classified.remediation, &(&1 =~ "mix dala.icon"))
      refute Enum.any?(classified.remediation, &(&1 =~ "mix dala.install"))
    end

    test "falls back to a nameless summary when the missing resource cannot be extracted" do
      output = """
      Android resource linking failed
      error: failed processing manifest.
      """

      classified =
        FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

      assert classified.data.cause == "resource_linking"
      assert classified.data.resource == nil
      assert classified.summary =~ "resource linking"
      assert classified.detail =~ "Android resource linking failed"
    end
  end
end
