defmodule DalaDev.DoctorPreflightTest do
  use DalaDev.DoctorCase

  alias DalaDev.{Diagnostic, Diagnostics, Doctor}

  describe "preflight/2" do
    test "returns healthy diagnostics without printing", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      result =
        capture_run(fn ->
          diagnostics = Doctor.preflight(:all, cwd: tmp)

          assert Enum.all?(diagnostics, &match?(%Diagnostic{}, &1))
          refute Diagnostics.any_error?(diagnostics)
          assert Diagnostics.counts(diagnostics).warn == 0
          diagnostics
        end)

      assert result.stdout == ""
      assert result.stderr == ""
      assert {:ok, diagnostics} = result.outcome
      assert Enum.any?(diagnostics, &(&1.id == "doctor.tools.adb"))
      assert Enum.any?(diagnostics, &(&1.id == "doctor.project.elixir_lib"))
      assert Enum.any?(diagnostics, &(&1.id == "doctor.otp_cache.android"))

      refute Doctor.preflight_error?(:all, cwd: tmp)
    end

    test "returns error diagnostics in the selected operation's sections", %{tmp: tmp} do
      make_healthy_project(tmp, otp_caches: [:ios_sim])
      healthy_mocks()

      diagnostics = Doctor.preflight(:build, cwd: tmp)

      error = find_diagnostic(diagnostics, "doctor.otp_cache.android")
      assert error.severity == :error
      assert error.remediation != []
      assert Diagnostics.any_error?(diagnostics)
      assert Doctor.preflight_error?(:build, cwd: tmp)

      # Deploy/connect preflight does not include the OTP Cache section.
      refute Enum.any?(
               Doctor.preflight(:deploy, cwd: tmp),
               &(&1.id == "doctor.otp_cache.android")
             )

      refute Doctor.preflight_error?(:deploy, cwd: tmp)
      refute Doctor.preflight_error?(:connect, cwd: tmp)
    end

    test "includes project errors in build/deploy/connect preflight", %{tmp: tmp} do
      make_healthy_project(tmp, dala_config: [elixir_lib: :omit])
      healthy_mocks()

      for selection <- [:build, :deploy, :connect, :all] do
        diagnostics = Doctor.preflight(selection, cwd: tmp)
        error = find_diagnostic(diagnostics, "doctor.project.elixir_lib")
        assert error.severity == :error
        assert Doctor.preflight_error?(selection, cwd: tmp)
      end
    end

    test "warning-only preflight does not block", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_sys_cmd(fn
        "epmd", ["-names"], _opts -> {"epmd: daemon not running\n", 1}
        _cmd, _args, _opts -> :passthrough
      end)

      diagnostics = Doctor.preflight(:build, cwd: tmp)
      warning = find_diagnostic(diagnostics, "doctor.tools.epmd")

      assert warning.severity == :warn
      assert warning.detail =~ "daemon not running"
      assert Diagnostics.warning_only?(diagnostics)
      refute Diagnostics.any_error?(diagnostics)
      refute Doctor.preflight_error?(:build, cwd: tmp)
    end

    test "filters diagnostics by requested platform", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_find(fn
        "java", _orig -> nil
        name, orig -> orig.(name)
      end)

      android = Doctor.preflight(:android, cwd: tmp)
      java_error = find_diagnostic(android, "doctor.tools.android_java")
      assert java_error.severity == :error
      assert Doctor.preflight_error?(:android, cwd: tmp)
      # Android preflight excludes iOS-tagged diagnostics.
      refute find_diagnostic(android, "doctor.tools.xcrun")
      refute find_diagnostic(android, "doctor.otp_cache.ios_sim")

      ios = Doctor.preflight(:ios, cwd: tmp)
      refute find_diagnostic(ios, "doctor.tools.android_java")
      refute find_diagnostic(ios, "doctor.tools.android_gradle")
      refute Doctor.preflight_error?(:ios, cwd: tmp)

      # Explicit platform option overrides/selects filter.
      android_only = Doctor.preflight(:all, cwd: tmp, platforms: [:android])
      assert find_diagnostic(android_only, "doctor.tools.android_java")
      refute find_diagnostic(android_only, "doctor.tools.xcrun")
    end

    test "macOS iOS platform filter excludes missing xcodebuild for Android", %{tmp: tmp} do
      if macos?() do
        make_healthy_project(tmp)
        healthy_mocks()

        override_find(fn
          "xcodebuild", _orig -> nil
          name, orig -> orig.(name)
        end)

        ios = Doctor.preflight(:ios, cwd: tmp)
        assert find_diagnostic(ios, "doctor.tools.xcodebuild").severity == :error

        android = Doctor.preflight(:android, cwd: tmp)
        refute find_diagnostic(android, "doctor.tools.xcodebuild")
        refute Doctor.preflight_error?(:android, cwd: tmp)
      else
        assert true
      end
    end

    test "accepts section-name lists and custom sections", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      diagnostics = Doctor.preflight(["Project"], cwd: tmp)

      assert Enum.all?(diagnostics, &String.starts_with?(&1.id, "doctor.project."))
      assert find_diagnostic(diagnostics, "doctor.project.dala_exs")
      refute find_diagnostic(diagnostics, "doctor.tools.adb")

      custom = Doctor.preflight(:all, cwd: tmp, sections: ["Environment"])
      assert Enum.all?(custom, &String.starts_with?(&1.id, "doctor.environment."))
      assert find_diagnostic(custom, "doctor.environment.port_4200")
    end

    test "mode-aware preflight separates fast deploy, native build, and connect", %{tmp: tmp} do
      # Missing OTP cache would fail build/native preflight but must not block fast deploy/connect.
      make_healthy_project(tmp, otp_caches: [:ios_sim])
      healthy_mocks()

      refute Enum.any?(
               Doctor.preflight(:deploy, cwd: tmp, platforms: [:android]),
               &(&1.id == "doctor.otp_cache.android")
             )

      refute Enum.any?(
               Doctor.preflight(:connect, cwd: tmp, platforms: [:android]),
               &(&1.id == "doctor.otp_cache.android")
             )

      build = Doctor.preflight(:build, cwd: tmp, platforms: [:android])
      assert find_diagnostic(build, "doctor.otp_cache.android").severity == :error
      refute find_diagnostic(build, "doctor.devices.android")

      native_deploy = Doctor.preflight(:deploy_native, cwd: tmp, platforms: [:android])
      assert find_diagnostic(native_deploy, "doctor.otp_cache.android").severity == :error
      assert find_diagnostic(native_deploy, "doctor.devices.android")
    end
  end
end
