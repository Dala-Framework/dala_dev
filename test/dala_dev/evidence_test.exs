defmodule DalaDev.EvidenceTest do
  use ExUnit.Case, async: true

  alias DalaDev.{Diagnostic, Evidence}

  setup do
    tmp =
      Path.join(System.tmp_dir!(), "dala_evidence_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)

    on_exit(fn -> File.rm_rf!(tmp) end)
    %{tmp: tmp}
  end

  describe "run/3" do
    test "captures successful command output and writes a log artifact", %{tmp: tmp} do
      log_dir = Path.join(tmp, "logs")

      result =
        Evidence.run("gradle", ["assembleDebug"],
          log_dir: log_dir,
          stage: :gradle,
          exec: fn "gradle", ["assembleDebug"], _opts -> {"BUILD SUCCESSFUL\n", 0} end
        )

      assert result.ok
      assert result.exit_code == 0
      assert result.output == "BUILD SUCCESSFUL\n"
      assert result.excerpt =~ "BUILD SUCCESSFUL"
      assert result.stage == :gradle
      assert File.regular?(result.log_path)
      log = File.read!(result.log_path)
      assert log =~ "gradle assembleDebug"
      assert log =~ "BUILD SUCCESSFUL"
    end

    test "captures non-zero exit output, log path, and diagnostic evidence", %{tmp: tmp} do
      log_dir = Path.join(tmp, "logs")

      result =
        Evidence.run("bash", ["ios/build.sh"],
          log_dir: log_dir,
          stage: :build_script,
          exec: fn "bash", ["ios/build.sh"], _opts ->
            {"line 1\nxcodebuild: error: signing failed\n", 65}
          end
        )

      refute result.ok
      assert result.exit_code == 65
      assert result.error == :exit_status
      assert File.regular?(result.log_path)

      diagnostic =
        Evidence.diagnostic(result, "build.ios.script", "iOS build failed",
          remediation: ["Open Xcode and select a team"]
        )

      assert %Diagnostic{severity: :error} = diagnostic
      assert diagnostic.log_path == result.log_path
      assert diagnostic.data.exit_code == 65
      assert diagnostic.data.stage == :build_script
      assert diagnostic.data.command == "bash ios/build.sh"
      assert diagnostic.detail =~ "exit 65"
      assert diagnostic.detail =~ "signing failed"
      assert diagnostic.remediation == ["Open Xcode and select a team"]
    end

    test "missing executable becomes a structured diagnostic instead of raising", %{tmp: tmp} do
      result =
        Evidence.run("definitely-not-a-real-tool-#{System.unique_integer([:positive])}", [],
          log_dir: Path.join(tmp, "logs")
        )

      refute result.ok
      assert result.error == :missing_executable
      assert result.exit_code == nil
      assert result.excerpt =~ "executable not found"

      diagnostic =
        Evidence.diagnostic(result, "tools.missing", "Required tool missing",
          remediation: ["Install the tool"]
        )

      assert diagnostic.severity == :error
      assert diagnostic.detail =~ "executable not found"
      assert diagnostic.remediation == ["Install the tool"]
    end

    test "large output tails are bounded while the full output is conserved on disk", %{tmp: tmp} do
      log_dir = Path.join(tmp, "logs")
      output_lines = for i <- 1..200, do: "output line #{i}"
      full_output = Enum.join(output_lines, "\n") <> "\n"

      result =
        Evidence.run("build", [],
          log_dir: log_dir,
          max_lines: 5,
          max_bytes: 200,
          exec: fn "build", [], _opts -> {full_output, 1} end
        )

      assert result.output == full_output
      assert String.length(result.excerpt) <= 200
      assert result.excerpt =~ "output line 200"
      refute result.excerpt =~ "output line 1\n"
      refute result.excerpt =~ "output line 100"

      log = File.read!(result.log_path)
      assert log =~ "output line 1\n"
      assert log =~ "output line 200"
    end

    test "prunes old logs down to the retention limit", %{tmp: tmp} do
      log_dir = Path.join(tmp, "logs")

      paths =
        for i <- 1..6 do
          result =
            Evidence.run("tool", [to_string(i)],
              log_dir: log_dir,
              retention: 3,
              exec: fn "tool", [arg], _opts -> {"output #{arg}", 0} end
            )

          result.log_path
        end

      remaining = Path.wildcard(Path.join(log_dir, "*.log"))
      assert length(remaining) == 3
      assert length(Enum.uniq(paths)) == 6
    end

    test "nil log_dir falls back to default log dir instead of crashing" do
      label = "nil-log-dir-#{System.unique_integer([:positive])}"

      result =
        Evidence.run("tool", ["ok"],
          log_dir: nil,
          label: label,
          exec: fn "tool", ["ok"], _opts -> {"ok\n", 0} end
        )

      try do
        assert result.ok
        assert is_binary(result.log_path)
        assert String.starts_with?(result.log_path, Evidence.default_log_dir())
        assert File.exists?(result.log_path)
        assert File.read!(result.log_path) =~ "ok"
      after
        # Clean up the artifact written to the real default log dir.
        if is_binary(result.log_path), do: File.rm(result.log_path)
      end
    end
  end

  describe "prune_logs/2" do
    test "nil log_dir is a no-op" do
      assert :ok == Evidence.prune_logs(nil)
      assert :ok == Evidence.prune_logs(nil, 5)
    end
  end
end
