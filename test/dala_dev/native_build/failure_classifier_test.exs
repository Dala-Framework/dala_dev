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
    ninja: error: '/tmp/deps/dala/android/jni/rust/target/aarch64-linux-android/release/libdala_beam.a', needed by 'libsecondapp.so', missing and no known rule to make it
    """

    classified =
      FailureClassifier.classify_android(:gradle, result(output), %{label: "Gradle build"})

    assert classified.data.cause == "rust_android"
    assert classified.summary =~ "libdala_beam.a"
    assert Enum.any?(classified.remediation, &(&1 =~ "rustup target add"))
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
end
