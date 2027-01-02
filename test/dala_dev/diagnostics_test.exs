defmodule DalaDev.DiagnosticsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.{Diagnostic, Diagnostics, Output}

  setup do
    Output.configure(quiet: false, json: false, verbose: false)
    on_exit(fn -> Output.configure(quiet: false, json: false, verbose: false) end)
    :ok
  end

  describe "Diagnostic" do
    test "constructors set fields and defaults" do
      ok = Diagnostic.ok("doctor.tools.adb", "adb found", detail: "/usr/bin/adb")
      warn = Diagnostic.warn("doctor.tools.epmd", "epmd not running")
      error = Diagnostic.error("doctor.project.config", "malformed dala.exs")

      assert ok.severity == :ok
      assert ok.summary == "adb found"
      assert ok.detail == "/usr/bin/adb"
      assert ok.remediation == nil
      assert warn.severity == :warn
      assert error.severity == :error
      assert error.data == %{}
    end

    test "success diagnostics drop remediation noise" do
      ok = Diagnostic.ok("x", "fine", remediation: "do not show")
      assert ok.remediation == nil
      assert Diagnostic.to_map(ok)["remediation"] == []
    end

    test "to_map returns JSON-ready string-keyed data" do
      diagnostic =
        Diagnostic.error("build.android.gradle", "Gradle failed",
          detail: "exit 1\nFAILURE",
          remediation: ["Run mix dala.install"],
          log_path: ".dala/logs/gradle.log",
          data: %{stage: :gradle, exit_code: 1, nested: %{platform: :android}}
        )

      map = Diagnostic.to_map(diagnostic)
      assert map["id"] == "build.android.gradle"
      assert map["severity"] == "error"
      assert map["summary"] == "Gradle failed"
      assert map["detail"] == "exit 1\nFAILURE"
      assert map["remediation"] == ["Run mix dala.install"]
      assert map["log_path"] == ".dala/logs/gradle.log"

      assert map["data"] == %{
               "stage" => "gradle",
               "exit_code" => 1,
               "nested" => %{"platform" => "android"}
             }

      encoded = Jason.encode!(Diagnostic.to_map(diagnostic))
      assert {:ok, decoded} = Jason.decode(encoded)
      assert decoded["id"] == "build.android.gradle"
    end
  end

  describe "Diagnostics aggregation" do
    setup do
      diagnostics = [
        Diagnostic.ok("a", "ok"),
        Diagnostic.warn("b", "warn"),
        Diagnostic.error("c", "error"),
        Diagnostic.error("d", "error 2")
      ]

      %{diagnostics: diagnostics}
    end

    test "counts by severity", %{diagnostics: diagnostics} do
      assert Diagnostics.counts(diagnostics) == %{ok: 1, warn: 1, error: 2}
    end

    test "any_error?/1 reflects error diagnostics", %{diagnostics: diagnostics} do
      assert Diagnostics.any_error?(diagnostics)
      refute Diagnostics.any_error?([Diagnostic.ok("a", "ok"), Diagnostic.warn("b", "warn")])
    end

    test "warning-only runs are identifiable", %{diagnostics: diagnostics} do
      assert Diagnostics.warning_only?([Diagnostic.warn("b", "warn")])
      refute Diagnostics.warning_only?(diagnostics)
      refute Diagnostics.warning_only?([Diagnostic.ok("a", "ok")])
    end

    test "to_json encodes an array of maps" do
      json = Diagnostics.to_json([Diagnostic.ok("a", "ok"), Diagnostic.error("b", "bad")])
      assert {:ok, [first, second]} = Jason.decode(json)
      assert first["severity"] == "ok"
      assert second["severity"] == "error"
    end
  end

  describe "failed-run exit helper" do
    test "warning-only runs do not raise" do
      assert :ok =
               Diagnostics.fail_if_errors!([
                 Diagnostic.ok("a", "ok"),
                 Diagnostic.warn("b", "warning")
               ])
    end

    test "errors raise Mix.Error with a count" do
      assert_raise Mix.Error, ~r/2 check\(s\) failed, 1 warning\(s\)/, fn ->
        Diagnostics.fail_if_errors!([
          Diagnostic.warn("a", "warning"),
          Diagnostic.error("b", "bad"),
          Diagnostic.error("c", "worse")
        ])
      end
    end
  end

  describe "human rendering" do
    test "prints summaries, remediation, and detail in human mode" do
      output =
        capture_io(fn ->
          Diagnostics.render([
            Diagnostic.ok("a", "all good", detail: "v1.0"),
            Diagnostic.warn("b", "stale cache", remediation: ["Run mix dala.doctor"]),
            Diagnostic.error("c", "missing tool", remediation: ["brew install adb"])
          ])
        end)

      assert output =~ "all good"
      assert output =~ "v1.0"
      assert output =~ "stale cache"
      assert output =~ "Run mix dala.doctor"
      assert output =~ "missing tool"
      assert output =~ "brew install adb"
    end

    test "quiet mode prints only error diagnostics and their remediation" do
      Output.configure(quiet: true)

      output =
        capture_io(fn ->
          Diagnostics.render([
            Diagnostic.ok("a", "hidden ok"),
            Diagnostic.warn("b", "hidden warning", remediation: ["hidden warning fix"]),
            Diagnostic.error("c", "visible error", remediation: ["visible fix"])
          ])
        end)

      refute output =~ "hidden ok"
      refute output =~ "hidden warning"
      refute output =~ "hidden warning fix"
      assert output =~ "visible error"
      assert output =~ "visible fix"
    end

    test "verbose mode includes command, detail, and log path evidence" do
      Output.configure(verbose: true)

      output =
        capture_io(fn ->
          Diagnostics.render([
            Diagnostic.error("build.android.gradle", "Gradle failed",
              detail: "FAILURE: SDK missing",
              log_path: ".dala/logs/gradle.log",
              remediation: ["Set ANDROID_HOME"],
              data: %{command: "cd android && ./gradlew assembleDebug"}
            )
          ])
        end)

      assert output =~ "Gradle failed"
      assert output =~ "FAILURE: SDK missing"
      assert output =~ ".dala/logs/gradle.log"
      assert output =~ "cd android && ./gradlew assembleDebug"
      assert output =~ "Set ANDROID_HOME"
    end
  end
end
