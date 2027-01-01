defmodule DalaDev.DoctorChecksTest do
  use DalaDev.DoctorCase

  alias DalaDev.{Doctor, OtpDownloader}

  defp project_report(tmp, opts) do
    Doctor.report(Keyword.merge([cwd: tmp], opts))
  end

  describe "project configuration checks" do
    test "reports missing, placeholder, invalid, and missing-path elixir_lib", %{tmp: tmp} do
      healthy_mocks()

      cases = [
        {:omit, "not set"},
        {"/path/to/elixir/lib", "placeholder"},
        {123, "invalid value"},
        {Path.join(tmp, "missing-elixir-lib"), "path not found"}
      ]

      for {value, expected} <- cases do
        # Each case gets its own unique temp project? Reuse tmp but overwrite dala.exs.
        make_healthy_project(tmp, dala_config: [elixir_lib: value])
        report = project_report(tmp, sections: ["Project"])
        diagnostic = find_diagnostic(report, "doctor.project.elixir_lib")

        assert diagnostic, "expected elixir_lib diagnostic for #{inspect(value)}"
        assert diagnostic.severity == :error
        assert diagnostic.summary =~ "elixir_lib"
        assert diagnostic.summary =~ expected
        assert diagnostic.remediation != []
        assert Enum.any?(diagnostic.remediation, &(&1 =~ "dala.install" or &1 =~ "dala.exs"))
      end
    end

    test "reports valid elixir_lib as ok", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      report = project_report(tmp, sections: ["Project"])
      diagnostic = find_diagnostic(report, "doctor.project.elixir_lib")
      assert diagnostic.severity == :ok
      assert diagnostic.summary =~ "elixir_lib"
      assert diagnostic.remediation == nil
    end

    test "reports dala_dir placeholder and bundle_id warning", %{tmp: tmp} do
      healthy_mocks()
      make_healthy_project(tmp, dala_config: [dala_dir: "/path/to/dala", bundle_id: :omit])

      report = project_report(tmp, sections: ["Project"])

      assert find_diagnostic(report, "doctor.project.dala_dir").severity == :error
      assert find_diagnostic(report, "doctor.project.dala_dir").summary =~ "placeholder"
      assert find_diagnostic(report, "doctor.project.bundle_id").severity == :warn
    end
  end

  describe ".tool-versions expectations" do
    test "matching active Elixir and OTP are reported ok", %{tmp: tmp} do
      active_elixir = System.version()
      active_otp = :erlang.system_info(:otp_release) |> to_string()

      make_healthy_project(tmp,
        tool_versions: """
        # project toolchain
        elixir #{active_elixir}-otp-28
        erlang #{active_otp}.2
        nodejs 22.0.0
        """
      )

      healthy_mocks()
      report = project_report(tmp, sections: ["Project"])

      diagnostic = find_diagnostic(report, "doctor.project.tool_versions")
      assert diagnostic.severity == :ok
      assert diagnostic.data.expectations["elixir"] == "#{active_elixir}-otp-28"
      assert diagnostic.data.expectations["erlang"] == "#{active_otp}.2"
    end

    test "mismatched expectations warn and name both versions", %{tmp: tmp} do
      make_healthy_project(tmp,
        tool_versions: """
        elixir 0.0.1
        erlang 1
        """
      )

      healthy_mocks()
      report = project_report(tmp, sections: ["Project"])

      diagnostic = find_diagnostic(report, "doctor.project.tool_versions")
      assert diagnostic.severity == :warn
      assert diagnostic.summary =~ "mismatch"
      assert diagnostic.detail =~ "elixir: expected 0.0.1, active #{System.version()}"
      assert diagnostic.detail =~ "erlang: expected 1, active"
      assert Enum.any?(diagnostic.remediation, &(&1 =~ "mise install" or &1 =~ "asdf install"))
    end

    test "missing .tool-versions is reported ok", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      report = project_report(tmp, sections: ["Project"])
      diagnostic = find_diagnostic(report, "doctor.project.tool_versions")
      assert diagnostic.severity == :ok
      assert diagnostic.summary =~ "not declared"
    end
  end

  describe "Android toolchain checks" do
    test "reports missing java, old JDK, and unsupported newer JDK", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_find(fn
        "java", _orig -> nil
        name, orig -> orig.(name)
      end)

      report = project_report(tmp, sections: ["Tools"])
      assert find_diagnostic(report, "doctor.tools.android_java").severity == :error
      assert find_diagnostic(report, "doctor.tools.android_java").summary =~ "java"

      healthy_mocks()

      override_sys_cmd(fn
        "/usr/bin/java", ["-version"], _opts ->
          {"openjdk version \"11.0.1\" 2023-10-17\n", 0}

        _cmd, _args, _opts ->
          :passthrough
      end)

      old = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_java")
      assert old.severity == :error
      assert old.summary =~ "JDK 11"
      assert old.remediation != []

      healthy_mocks()

      override_sys_cmd(fn
        "/usr/bin/java", ["-version"], _opts ->
          {"openjdk version \"25\" 2025-09-16\n", 0}

        _cmd, _args, _opts ->
          :passthrough
      end)

      newer =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_java")

      assert newer.severity == :warn
      assert newer.summary =~ "JDK 25"
      assert newer.remediation != []
    end

    test "reports failed java -version command as an error", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_sys_cmd(fn
        "/usr/bin/java", ["-version"], _opts ->
          {"Error: could not create the Java Virtual Machine\n", 1}

        _cmd, _args, _opts ->
          :passthrough
      end)

      diagnostic =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_java")

      assert diagnostic.severity == :error
      assert diagnostic.summary =~ "java -version failed"
      assert diagnostic.detail =~ "could not create"
    end

    test "reports valid JDK 21 as ok", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      diagnostic =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_java")

      assert diagnostic.severity == :ok
      assert diagnostic.summary =~ "openjdk version \"21"
    end

    test "reports missing and non-executable gradlew", %{tmp: tmp} do
      healthy_mocks()

      make_healthy_project(tmp, gradlew: :missing)

      missing =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_gradle")

      assert missing.severity == :error
      assert missing.summary =~ "not found"
      assert missing.remediation != []

      make_healthy_project(tmp, gradlew: :nonexec)

      nonexec =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_gradle")

      assert nonexec.severity == :error
      assert nonexec.summary =~ "not executable"

      make_healthy_project(tmp, gradlew: :executable)

      ok =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_gradle")

      assert ok.severity == :ok
    end

    test "reports Android SDK env path errors and warnings", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      prev_ah = System.get_env("ANDROID_HOME")
      prev_asr = System.get_env("ANDROID_SDK_ROOT")

      on_exit(fn ->
        if prev_ah, do: System.put_env("ANDROID_HOME", prev_ah)
        if prev_asr, do: System.put_env("ANDROID_SDK_ROOT", prev_asr)
      end)

      System.put_env("ANDROID_HOME", Path.join(tmp, "missing-sdk"))
      System.delete_env("ANDROID_SDK_ROOT")

      bad = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_sdk")
      assert bad.severity == :error
      assert bad.summary =~ "missing path"
      assert bad.remediation != []

      System.delete_env("ANDROID_HOME")
      System.put_env("ANDROID_SDK_ROOT", Path.join(tmp, "sdk"))

      ok = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_sdk")
      assert ok.severity == :ok
      assert ok.summary =~ "sdk"

      # No env and no local.properties sdk.dir => warning.
      File.rm!(Path.join(tmp, "android/local.properties"))
      System.delete_env("ANDROID_SDK_ROOT")

      warning =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.android_sdk")

      assert warning.severity == :warn
      assert warning.summary =~ "ANDROID_HOME not set"
    end
  end

  describe "macOS toolchain checks" do
    test "reports missing xcodebuild, old Xcode, and failed xcodebuild -version", %{tmp: tmp} do
      if macos?() do
        make_healthy_project(tmp)
        healthy_mocks()

        override_find(fn
          "xcodebuild", _orig -> nil
          name, orig -> orig.(name)
        end)

        report = project_report(tmp, sections: ["Tools"])
        assert find_diagnostic(report, "doctor.tools.xcodebuild").severity == :error

        healthy_mocks()

        override_sys_cmd(fn
          "xcodebuild", ["-version"], _opts ->
            {"Xcode 14.0\nBuild version 14A309\n", 0}

          _cmd, _args, _opts ->
            :passthrough
        end)

        old = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.xcodebuild")
        assert old.severity == :error
        assert old.summary =~ "Xcode 14"

        healthy_mocks()

        override_sys_cmd(fn
          "xcodebuild", ["-version"], _opts ->
            {"xcodebuild: error: requires Xcode\n", 1}

          _cmd, _args, _opts ->
            :passthrough
        end)

        failed =
          find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.xcodebuild")

        assert failed.severity == :warn
        assert failed.detail =~ "requires Xcode"
      else
        assert true
      end
    end

    test "reports missing iOS build helpers", %{tmp: tmp} do
      if macos?() do
        make_healthy_project(tmp)
        healthy_mocks()

        make_healthy_project(tmp)
        healthy_mocks()

        override_find(fn
          "python3", _orig -> nil
          "rsync", _orig -> nil
          name, orig -> orig.(name)
        end)

        report = project_report(tmp, sections: ["Tools"])
        assert find_diagnostic(report, "doctor.tools.ios_python3").severity == :error
        assert find_diagnostic(report, "doctor.tools.ios_rsync").severity == :error

        healthy_mocks()

        report = project_report(tmp, sections: ["Tools"])
        assert find_diagnostic(report, "doctor.tools.ios_python3").severity == :ok
        assert find_diagnostic(report, "doctor.tools.ios_rsync").severity == :ok
      else
        assert true
      end
    end

    test "reports missing xcrun", %{tmp: tmp} do
      if macos?() do
        make_healthy_project(tmp)
        healthy_mocks()

        override_find(fn
          "xcrun", _orig -> nil
          name, orig -> orig.(name)
        end)

        report = project_report(tmp, sections: ["Tools"])
        assert find_diagnostic(report, "doctor.tools.xcrun").severity == :error
      else
        assert true
      end
    end
  end

  describe "shared tool health checks" do
    test "version manager detection", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_find(fn
        "mise", _orig -> nil
        "asdf", _orig -> nil
        name, orig -> orig.(name)
      end)

      warning =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.version_manager")

      assert warning.severity == :warn
      assert warning.remediation != []

      healthy_mocks()

      ok =
        find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.version_manager")

      assert ok.severity == :ok
    end

    test "epmd missing and not running", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_find(fn
        "epmd", _orig -> nil
        name, orig -> orig.(name)
      end)

      missing = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.epmd")
      assert missing.severity == :error
      assert missing.remediation != []

      healthy_mocks()

      override_sys_cmd(fn
        "epmd", ["-names"], _opts -> {"epmd: daemon not running\n", 1}
        _cmd, _args, _opts -> :passthrough
      end)

      warn = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.epmd")
      assert warn.severity == :warn
      assert warn.summary =~ "not running"
      assert warn.detail =~ "daemon not running"
    end

    test "adb presence and health command outcomes", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()

      override_find(fn
        "adb", _orig -> nil
        name, orig -> orig.(name)
      end)

      missing = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.adb")
      assert missing.severity == :error
      assert missing.remediation != []
      refute find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.adb_health")

      healthy_mocks()

      override_sys_cmd(fn
        "adb", ["version"], _opts ->
          {"Android Debug Bridge version 1.0.41\nVersion 35.0.0\n", 0}

        _cmd, _args, _opts ->
          :passthrough
      end)

      ok = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.adb_health")
      assert ok.severity == :ok
      assert ok.summary =~ "Android Debug Bridge version 1.0.41"

      healthy_mocks()

      override_sys_cmd(fn
        "adb", ["version"], _opts ->
          {"error: cannot connect to daemon\n", 1}

        _cmd, _args, _opts ->
          :passthrough
      end)

      warn = find_diagnostic(project_report(tmp, sections: ["Tools"]), "doctor.tools.adb_health")
      assert warn.severity == :warn
      assert warn.detail =~ "cannot connect to daemon"
      assert warn.remediation != []
    end
  end

  describe "OTP cache checks" do
    test "reports missing and incomplete Android cache", %{tmp: tmp} do
      healthy_mocks()
      make_healthy_project(tmp, otp_caches: [:ios_sim])

      report = project_report(tmp, sections: ["OTP Cache"])
      missing = find_diagnostic(report, "doctor.otp_cache.android")
      assert missing.severity == :error
      assert missing.summary =~ "not downloaded"
      assert missing.data.cache_dir == OtpDownloader.android_otp_dir()
      assert missing.remediation != []

      dir = OtpDownloader.android_otp_dir()
      File.mkdir_p!(Path.join(dir, "bin"))
      # Directory exists but no erts-* yet.
      incomplete =
        find_diagnostic(project_report(tmp, sections: ["OTP Cache"]), "doctor.otp_cache.android")

      assert incomplete.severity == :error
      assert incomplete.summary =~ "no erts-*"

      bin = Path.join(dir, "erts-14.0/bin")
      File.mkdir_p!(bin)

      for name <- ~w(erl_child_setup epmd inet_gethost) do
        path = Path.join(bin, name)
        File.write!(path, DalaDev.Test.AndroidElfFixtures.aligned_elf64())
        File.chmod!(path, 0o755)
      end

      ok =
        find_diagnostic(project_report(tmp, sections: ["OTP Cache"]), "doctor.otp_cache.android")

      assert ok.severity == :ok
      assert ok.summary =~ "erts-14.0"
    end

    test "checks arm32 cache only when its directory exists", %{tmp: tmp} do
      healthy_mocks()
      make_healthy_project(tmp, otp_caches: [:android, :ios_sim])

      refute find_diagnostic(
               project_report(tmp, sections: ["OTP Cache"]),
               "doctor.otp_cache.android_arm32"
             )

      write_otp_cache(:android_arm32)

      ok =
        find_diagnostic(
          project_report(tmp, sections: ["OTP Cache"]),
          "doctor.otp_cache.android_arm32"
        )

      assert ok.severity == :ok

      File.rm_rf!(Path.join(OtpDownloader.android_otp_dir("armeabi-v7a"), "erts-14.0"))

      bad =
        find_diagnostic(
          project_report(tmp, sections: ["OTP Cache"]),
          "doctor.otp_cache.android_arm32"
        )

      assert bad.severity == :error
    end

    test "iOS simulator cache is checked on macOS", %{tmp: tmp} do
      healthy_mocks()
      make_healthy_project(tmp, otp_caches: [:android])

      if macos?() do
        report = project_report(tmp, sections: ["OTP Cache"])
        bad = find_diagnostic(report, "doctor.otp_cache.ios_sim")
        assert bad.severity == :error
        assert bad.summary =~ "not downloaded"

        write_otp_cache(:ios_sim)

        ok =
          find_diagnostic(
            project_report(tmp, sections: ["OTP Cache"]),
            "doctor.otp_cache.ios_sim"
          )

        assert ok.severity == :ok
      else
        assert true
      end
    end

    test "physical iOS cache is checked when physical signing is configured", %{tmp: tmp} do
      healthy_mocks()

      make_healthy_project(tmp,
        dala_config: [ios_team_id: "TEAM12345"],
        otp_caches: [:android, :ios_sim]
      )

      if macos?() do
        report = project_report(tmp, sections: ["OTP Cache"])
        missing = find_diagnostic(report, "doctor.otp_cache.ios_device")
        assert missing.severity == :error
        assert missing.summary =~ "not downloaded"

        # Partial cache with erts but missing EPMD source files.
        dir = OtpDownloader.ios_device_otp_dir()
        File.mkdir_p!(Path.join(dir, "erts-14.0/bin"))

        incomplete =
          find_diagnostic(
            project_report(tmp, sections: ["OTP Cache"]),
            "doctor.otp_cache.ios_device"
          )

        assert incomplete.severity == :error
        assert incomplete.summary =~ "EPMD sources"
        assert incomplete.remediation != []

        write_otp_cache(:ios_device)

        ok =
          find_diagnostic(
            project_report(tmp, sections: ["OTP Cache"]),
            "doctor.otp_cache.ios_device"
          )

        assert ok.severity == :ok
        assert ok.data.cache_dir == dir
      else
        assert true
      end
    end

    test "physical iOS cache is not reported for simulator-only projects", %{tmp: tmp} do
      healthy_mocks()
      make_healthy_project(tmp, otp_caches: [:android, :ios_sim])

      if macos?() do
        report = project_report(tmp, sections: ["OTP Cache"])
        refute find_diagnostic(report, "doctor.otp_cache.ios_device")
      else
        assert true
      end
    end
  end

  describe "native build readiness checks" do
    test "reports missing Android Rust libraries/prereqs and ok when present", %{tmp: tmp} do
      make_healthy_project(tmp, android_rust_libs: false)
      healthy_mocks()

      # Missing libs and missing cargo/ndk in this test environment => actionable error.
      report = project_report(tmp, sections: ["Build"])
      diag = find_diagnostic(report, "doctor.build.android_rust")
      assert diag
      assert diag.severity == :error
      assert diag.summary =~ "Rust" or diag.summary =~ "NDK" or diag.summary =~ "library"
      assert is_list(diag.remediation)
      assert diag.remediation != []
      assert diag.data.platform == :android

      # Present libs => ok.
      for target <- ["aarch64-linux-android", "armv7-linux-androideabi"] do
        path =
          Path.join([
            tmp,
            "android",
            "jni",
            "rust",
            "target",
            target,
            "release",
            "libdala_beam.a"
          ])

        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "ok")
      end

      report2 = project_report(tmp, sections: ["Build"])
      ok = find_diagnostic(report2, "doctor.build.android_rust")
      assert ok.severity == :ok
      assert ok.summary =~ "present"
    end

    test "reports incomplete iOS physical signing config when physical build is configured", %{
      tmp: tmp
    } do
      make_healthy_project(tmp,
        dala_config: [
          ios_team_id: "TEAMID",
          ios_sign_identity: :omit,
          ios_profile_uuid: "uuid-1"
        ]
      )

      healthy_mocks()

      report = project_report(tmp, sections: ["Build"])
      diag = find_diagnostic(report, "doctor.build.ios_signing")
      assert diag
      assert diag.severity == :error
      assert diag.summary =~ "signing"
      assert diag.detail =~ "ios_sign_identity"
      assert Enum.any?(diag.remediation, &(&1 =~ "dala.exs" or &1 =~ "provision"))

      # Android-only platform filter excludes iOS signing check.
      android_only = project_report(tmp, sections: ["Build"], platforms: [:android])
      refute find_diagnostic(android_only, "doctor.build.ios_signing")
    end
  end

  describe "launcher icon check" do
    test "warns in the Project section when the manifest launcher icon is missing", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()
      write_manifest!(tmp, ~s(<application android:icon="@mipmap/ic_launcher" />))

      report = project_report(tmp, sections: ["Project"])
      diagnostic = find_diagnostic(report, "doctor.project.launcher_icon")

      assert diagnostic.severity == :warn
      assert diagnostic.summary =~ "@mipmap/ic_launcher"
      assert diagnostic.summary =~ "missing"
      assert Enum.any?(diagnostic.remediation, &(&1 =~ "mix dala.icon"))
      assert Enum.any?(diagnostic.remediation, &(&1 =~ "mix dala.install"))
    end

    test "reports no warning when the manifest launcher icon has backing files", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()
      write_manifest!(tmp, ~s(<application android:icon="@mipmap/ic_launcher" />))

      icon =
        Path.join([tmp, "android", "app", "src", "main", "res", "mipmap-mdpi", "ic_launcher.png"])

      File.mkdir_p!(Path.dirname(icon))
      File.write!(icon, "png")

      report = project_report(tmp, sections: ["Project"])
      refute find_diagnostic(report, "doctor.project.launcher_icon")
    end

    test "reports no warning when the manifest declares no launcher icon", %{tmp: tmp} do
      make_healthy_project(tmp)
      healthy_mocks()
      write_manifest!(tmp, ~s(<application android:label="Demo" />))

      report = project_report(tmp, sections: ["Project"])
      refute find_diagnostic(report, "doctor.project.launcher_icon")
    end
  end

  defp write_manifest!(project_dir, application_xml) do
    path = Path.join([project_dir, "android", "app", "src", "main", "AndroidManifest.xml"])
    File.mkdir_p!(Path.dirname(path))

    File.write!(path, """
    <?xml version="1.0" encoding="utf-8"?>
    <manifest xmlns:android="http://schemas.android.com/apk/res/android">
      #{application_xml}
    </manifest>
    """)
  end
end
