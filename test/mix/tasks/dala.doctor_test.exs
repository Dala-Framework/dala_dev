defmodule Mix.Tasks.Dala.DoctorTest do
  use DalaDev.DoctorCase

  alias DalaDev.Output

  defp run_doctor(args, tmp) do
    File.cd!(tmp)
    capture_run(fn -> Mix.Tasks.Dala.Doctor.run(args) end)
  end

  describe "human output" do
    test "runs all checks and prints a report without crashing", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor([], tmp)

      assert {:ok, :ok} = result.outcome
      assert result.stdout =~ "Dala Doctor"
      assert result.stdout =~ "Tools"
      assert result.stdout =~ "Project"
      assert result.stdout =~ "Build"
      assert result.stdout =~ "OTP Cache"
      assert result.stdout =~ "Devices"
      assert result.stdout =~ "Environment"
      assert result.stdout =~ "All checks passed"
    end

    test "environment checks include port 4200 and version alignment", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor(["--section", "Environment"], tmp)
      assert {:ok, :ok} = result.outcome

      assert result.stdout =~ "Port 4200"
      assert result.stdout =~ "Version alignment"
      refute result.stdout =~ "Tools"
      refute result.stdout =~ "Devices"
    end

    test "raises Mix.Error on failures", %{tmp: tmp} do
      make_healthy_project(tmp, dala_config: [elixir_lib: :omit])
      healthy_mocks()

      result = run_doctor(["--section", "Project"], tmp)
      assert {:raise, %Mix.Error{message: message}} = result.outcome
      assert message =~ "check(s) failed"
      assert result.stdout =~ "elixir_lib"
      assert result.stdout =~ "failure(s)"
    end
  end

  describe "--json" do
    test "emits a single parseable JSON document on success", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor(["--json"], tmp)
      assert {:ok, :ok} = result.outcome

      assert {:ok, decoded} = Jason.decode(String.trim(result.stdout))

      assert decoded["ok"] == true
      assert decoded["exit_code"] == 0
      assert is_map(decoded["summary"])
      assert decoded["summary"]["error"] == 0
      assert is_list(decoded["sections"])
      assert Enum.map(decoded["sections"], & &1["name"]) == DalaDev.Doctor.section_names()
      assert is_list(decoded["diagnostics"])
      assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "doctor.tools.adb"))

      for diagnostic <- decoded["diagnostics"] do
        assert is_binary(diagnostic["id"])
        assert diagnostic["severity"] in ["ok", "warn", "error"]
        assert is_binary(diagnostic["summary"])
        assert is_list(diagnostic["remediation"])
        assert is_map(diagnostic["data"])
      end
    end

    test "emits JSON for a failing focused section before raising non-zero", %{tmp: tmp} do
      make_healthy_project(tmp, dala_config: [elixir_lib: :omit])
      healthy_mocks()

      result = run_doctor(["--json", "--section", "Project"], tmp)
      assert {:raise, %Mix.Error{message: message}} = result.outcome
      assert message =~ "check(s) failed"

      assert {:ok, decoded} = Jason.decode(String.trim(result.stdout))
      assert decoded["ok"] == false
      assert decoded["exit_code"] == 1
      assert decoded["summary"]["error"] > 0

      assert Enum.map(decoded["sections"], & &1["name"]) == ["Project"]

      diagnostic = Enum.find(decoded["diagnostics"], &(&1["id"] == "doctor.project.elixir_lib"))
      assert diagnostic["severity"] == "error"
      assert diagnostic["summary"] =~ "elixir_lib"
      assert diagnostic["remediation"] != []

      refute result.stdout =~ "Dala Doctor"
    end

    test "focused section only executes selected checks", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      # Make all other sections fail in ways Build should not surface.
      File.rm_rf!(Path.join(tmp, "android"))

      result = run_doctor(["--json", "--section", "Build"], tmp)
      assert {:ok, :ok} = result.outcome

      assert {:ok, decoded} = Jason.decode(String.trim(result.stdout))
      assert Enum.map(decoded["sections"], & &1["name"]) == ["Build"]
      assert Enum.all?(decoded["diagnostics"], &String.starts_with?(&1["id"], "doctor.build."))
    end

    test "unknown section is rejected listing valid section names", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor(["--json", "--section", "Bogus"], tmp)

      assert {:raise, %Mix.Error{message: message}} = result.outcome
      assert message =~ "unknown doctor section"
      assert message =~ "Bogus"

      assert {:ok, decoded} = Jason.decode(String.trim(result.stdout))
      assert decoded["ok"] == false
      assert decoded["exit_code"] == 1
      assert [diagnostic] = decoded["diagnostics"]
      assert diagnostic["id"] == "doctor.cli.invalid_section"
      assert diagnostic["severity"] == "error"

      for section <- DalaDev.Doctor.section_names() do
        assert message =~ section
        assert diagnostic["remediation"] |> hd() =~ section
      end
    end
  end

  describe "--quiet and --verbose" do
    test "quiet suppresses successful/informational lines but keeps errors and remediation", %{
      tmp: tmp
    } do
      make_healthy_project(tmp, dala_config: [elixir_lib: Path.join(tmp, "missing-lib")])
      healthy_mocks()

      result = run_doctor(["--quiet", "--section", "Project"], tmp)
      assert {:raise, %Mix.Error{}} = result.outcome

      assert result.stdout =~ "elixir_lib"
      assert result.stdout =~ "path not found"
      assert result.stdout =~ "Update dala.exs"
      refute result.stdout =~ "Dala Doctor"
      refute result.stdout =~ "dala.exs — found"
      refute result.stdout =~ "All checks passed"
    end

    test "quiet suppresses warnings and warning-only runs exit zero", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      Process.put(:dala_doctor_sys_cmd, fn
        "epmd", ["-names"], _opts ->
          {"epmd: daemon not running", 1}

        "xcodebuild", ["-version"], _opts ->
          {"Xcode 16.0\n", 0}

        "/usr/bin/java", ["-version"], _opts ->
          {"openjdk version \"21.0.1\"\n", 0}

        "adb", ["devices", "-l"], _opts ->
          {"List of devices attached\n", 0}

        "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts ->
          {"{\"devices\":{}}", 0}

        "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts ->
          {"", 1}

        _cmd, _args, _opts ->
          {"", 1}
      end)

      result = run_doctor(["--quiet", "--section", "Tools"], tmp)
      assert {:ok, :ok} = result.outcome
      refute result.stdout =~ "not running"
      refute result.stdout =~ "Dala Doctor"
    end

    test "verbose includes command evidence and captured output for warnings", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      Process.put(:dala_doctor_sys_cmd, fn
        "epmd", ["-names"], _opts ->
          {"epmd: daemon not running\n", 1}

        "xcodebuild", ["-version"], _opts ->
          {"Xcode 16.0\n", 0}

        "/usr/bin/java", ["-version"], _opts ->
          {"openjdk version \"21.0.1\"\n", 0}

        "adb", ["devices", "-l"], _opts ->
          {"List of devices attached\n", 0}

        "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts ->
          {"{\"devices\":{}}", 0}

        "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts ->
          {"", 1}

        _cmd, _args, _opts ->
          {"", 1}
      end)

      quiet_result = run_doctor(["--section", "Tools"], tmp)
      assert {:ok, :ok} = quiet_result.outcome
      assert quiet_result.stdout =~ "not running"
      refute quiet_result.stdout =~ "epmd: daemon not running\n"
      refute quiet_result.stdout =~ "command: epmd -names"

      verbose_result = run_doctor(["--verbose", "--section", "Tools"], tmp)
      assert {:ok, :ok} = verbose_result.outcome
      assert verbose_result.stdout =~ "command: epmd -names"
      assert verbose_result.stdout =~ "epmd: daemon not running"
    end
  end

  describe "flag parsing" do
    test "rejects unknown options without running checks", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor(["--bogus"], tmp)
      assert {:raise, %Mix.Error{message: message}} = result.outcome
      assert message =~ "invalid option"
      refute result.stdout =~ "Dala Doctor"
    end

    test "normalizes underscored flags", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result = run_doctor(["--section=Environment"], tmp)
      assert {:ok, :ok} = result.outcome

      assert result.stdout =~ "Port 4200"
      refute result.stdout =~ "Tools"
    end
  end

  test "output state is configured from flags", %{tmp: tmp} do
    make_healthy_project(tmp)
    healthy_mocks()
    File.cd!(tmp)

    result =
      capture_run(fn ->
        Mix.Tasks.Dala.Doctor.run(["--quiet", "--json", "--verbose"])
        {Output.quiet?(), Output.json?(), Output.verbose?()}
      end)

    assert {:ok, {true, true, true}} = result.outcome
  end
end
