defmodule DalaDev.DoctorRobustnessTest do
  use DalaDev.DoctorCase

  alias DalaDev.Doctor

  describe "malformed project configuration" do
    test "syntax errors in dala.exs become error diagnostics and other sections still run", %{
      tmp: tmp
    } do
      make_healthy_project(tmp)
      healthy_mocks()

      File.write!(Path.join(tmp, "dala.exs"), """
      import Config
      config :dala_dev, dala_dir: ]
      """)

      report = Doctor.report(cwd: tmp)

      diagnostic = find_diagnostic(report, "doctor.project.dala_exs")
      assert diagnostic.severity == :error
      assert diagnostic.summary =~ "could not be parsed"
      assert diagnostic.detail =~ Path.join(tmp, "dala.exs")
      assert diagnostic.detail =~ "syntax error" or diagnostic.detail =~ "invalid syntax"
      assert diagnostic.remediation != []
      assert Enum.any?(diagnostic.remediation, &(&1 =~ "dala.exs" or &1 =~ "dala.install"))
      assert diagnostic.data.file == Path.join(tmp, "dala.exs")

      # Independent sections still ran.
      assert find_diagnostic(report, "doctor.tools.adb")
      assert find_diagnostic(report, "doctor.build.compiled").severity == :ok
      assert find_diagnostic(report, "doctor.devices.android").severity == :ok
      assert find_diagnostic(report, "doctor.environment.port_4200").severity == :ok
    end

    test "configuration loader exceptions become diagnostics instead of crashing", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      report =
        Doctor.report(
          cwd: tmp,
          load_config: fn _file -> raise "boom config error" end
        )

      diagnostic = find_diagnostic(report, "doctor.project.dala_exs")
      assert diagnostic.severity == :error
      assert diagnostic.detail =~ "boom config error"
      assert diagnostic.remediation != []
    end

    test "invalid dala_dev configuration value is reported as a project error", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      File.write!(Path.join(tmp, "dala.exs"), """
      import Config
      config :dala_dev, :not_a_keyword
      """)

      report = Doctor.report(cwd: tmp)
      diagnostic = find_diagnostic(report, "doctor.project.dala_exs")
      assert diagnostic.severity == :error
      assert diagnostic.detail =~ Path.join(tmp, "dala.exs")

      # The config loader seam can also return a non-keyword dala_dev value.
      seam_report =
        Doctor.report(
          cwd: tmp,
          load_config: fn _file -> [dala_dev: :bad] end
        )

      seam_diagnostic = find_diagnostic(seam_report, "doctor.project.dala_exs")
      assert seam_diagnostic.severity == :error
      assert seam_diagnostic.detail =~ "keyword list"
    end

    test "run/1 prints the malformed config failure and exits non-zero", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()
      File.write!(Path.join(tmp, "dala.exs"), "import Config\nconfig :dala_dev, (\n")
      File.cd!(tmp)

      result = capture_run(fn -> Doctor.run(["--section", "Project", "--section", "Build"]) end)
      assert {:raise, %Mix.Error{}} = result.outcome
      assert result.stdout =~ "dala.exs — could not be parsed"
      assert result.stdout =~ "Build"
      assert result.stdout =~ "compiled"
    end
  end

  describe "unreadable project metadata" do
    test "unreadable mix.lock is reported and build checks continue", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      lock = Path.join(tmp, "mix.lock")
      File.rm!(lock)
      File.mkdir_p!(lock)

      report = Doctor.report(cwd: tmp, sections: ["Build"])

      diagnostic = find_diagnostic(report, "doctor.build.deps")
      assert diagnostic.severity == :error
      assert diagnostic.summary =~ "mix.lock could not be read"
      assert diagnostic.detail == lock
      assert diagnostic.data.error != nil
      assert diagnostic.remediation != []

      assert find_diagnostic(report, "doctor.build.compiled").severity == :ok
    end

    test "unreadable _build/dev/lib is reported as a compiled error", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      lib = Path.join(tmp, "_build/dev/lib")
      File.rm_rf!(lib)
      File.write!(lib, "not a directory")

      report = Doctor.report(cwd: tmp, sections: ["Build"])

      diagnostic = find_diagnostic(report, "doctor.build.compiled")
      assert diagnostic.severity == :error
      assert diagnostic.summary =~ "_build/dev/lib could not be read"
      assert diagnostic.detail == lib
      assert diagnostic.remediation != []
    end

    test "unreadable .tool-versions is reported as a project error", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      tool_versions = Path.join(tmp, ".tool-versions")
      File.mkdir_p!(tool_versions)

      report = Doctor.report(cwd: tmp, sections: ["Project"])

      diagnostic = find_diagnostic(report, "doctor.project.tool_versions")
      assert diagnostic.severity == :error
      assert diagnostic.summary =~ ".tool-versions could not be read"
      assert diagnostic.detail == tool_versions
      assert diagnostic.remediation != []

      assert find_diagnostic(report, "doctor.project.elixir_lib").severity == :ok
    end

    test "unreadable android/local.properties is reported when no SDK env is set", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      prev_ah = System.get_env("ANDROID_HOME")
      prev_asr = System.get_env("ANDROID_SDK_ROOT")
      System.delete_env("ANDROID_HOME")
      System.delete_env("ANDROID_SDK_ROOT")

      on_exit(fn ->
        if prev_ah, do: System.put_env("ANDROID_HOME", prev_ah)
        if prev_asr, do: System.put_env("ANDROID_SDK_ROOT", prev_asr)
      end)

      local_props = Path.join(tmp, "android/local.properties")
      File.rm!(local_props)
      File.mkdir_p!(local_props)

      report = Doctor.report(cwd: tmp, sections: ["Tools"])

      diagnostic = find_diagnostic(report, "doctor.tools.android_sdk")
      assert diagnostic.severity == :error
      assert diagnostic.summary =~ "android/local.properties could not be read"
      assert diagnostic.detail == local_props
      assert diagnostic.remediation != []
    end
  end
end
