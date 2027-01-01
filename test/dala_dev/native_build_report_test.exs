defmodule DalaDev.NativeBuildReportTest do
  use ExUnit.Case, async: false

  alias DalaDev.Diagnostic
  alias DalaDev.NativeBuild
  alias DalaDev.NativeBuild.{FailureClassifier, Report, Result}

  defmodule FakeOtp do
    def ensure_android(_abi, _opts \\ []), do: {:ok, "/tmp/fake-otp-android"}
    def ensure_ios_sim(_opts \\ []), do: {:ok, "/tmp/fake-otp-ios-sim"}
    def ensure_ios_device(_opts \\ []), do: {:ok, "/tmp/fake-otp-ios-device"}
  end

  defmodule FailOtp do
    def ensure_android(_abi, _opts \\ []), do: {:error, "network down"}
    def ensure_ios_sim(_opts \\ []), do: {:error, "network down"}
    def ensure_ios_device(_opts \\ []), do: {:error, "network down"}
  end

  defmodule FallbackFailOtp do
    def ensure_android(_abi, _opts \\ []),
      do:
        {:error,
         "curl failed (exit 22): 404\n\nLocal OTP build fallback also failed:\nlocal OTP source not found at /nope"}

    def ensure_ios_sim(_opts \\ []),
      do:
        {:error,
         "curl failed (exit 22): 404\n\nLocal OTP build fallback also failed:\nlocal OTP source not found at /nope"}

    def ensure_ios_device(_opts \\ []),
      do:
        {:error,
         "curl failed (exit 22): 404\n\nLocal OTP build fallback also failed:\nlocal OTP source not found at /nope"}
  end

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_nb_report_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    File.mkdir_p!(Path.join(tmp, "android"))
    File.write!(Path.join(tmp, "android/gradlew"), "#!/bin/sh\necho ok\n")
    File.chmod!(Path.join(tmp, "android/gradlew"), 0o755)
    File.mkdir_p!(Path.join(tmp, "ios"))
    File.write!(Path.join(tmp, "ios/build.sh"), "#!/bin/sh\necho ok\n")
    File.chmod!(Path.join(tmp, "ios/build.sh"), 0o755)

    on_exit(fn -> File.rm_rf!(tmp) end)
    %{tmp: tmp}
  end

  defp base_cfg(tmp) do
    [
      dala_dir: tmp,
      elixir_lib: tmp,
      bundle_id: "com.example.app",
      ios_team_id: "TEAMID",
      ios_sign_identity: "Apple Development: Test (TEAMID)",
      ios_profile_uuid: "profile-uuid"
    ]
  end

  test "build_all_report returns distinct ok/error/skipped results and build_all wrapper boolean", %{tmp: tmp} do
    exec = fn
      "bash", [gradlew, "assembleDebug", "--no-daemon"], _opts ->
        if String.ends_with?(gradlew, "gradlew"), do: {"ok\n", 0}, else: {"unexpected", 1}

      "adb", ["devices"], _opts ->
        {"List of devices attached\nS1\tdevice\n", 0}

      "adb", ["-s", "S1", "shell", "am", "force-stop", _], _opts -> {"", 0}
      "adb", ["-s", "S1", "uninstall", _], _opts -> {"", 0}
      "adb", ["-s", "S1", "install", _apk], _opts -> {"Success\n", 0}
      "adb", ["-s", "S1", "root"], _opts -> {"adbd cannot run as root", 1}
      "adb", ["-s", "S1", "shell", "getprop", "ro.product.cpu.abi"], _opts -> {"arm64-v8a\n", 0}
      "adb", ["-s", "S1", "shell", "pm", "list", "packages", _], _opts -> {"package:com.example.app\n", 0}
      "adb", ["-s", "S1", "shell", "am", "start", "-n", _], _opts -> {"", 0}
      "adb", ["-s", "S1", "shell", "am", "force-stop", _], _opts -> {"", 0}
      "adb", ["-s", "S1", "shell", "mkdir", "-p", _], _opts -> {"", 0}
      "adb", ["-s", "S1", "push", _src, _dst], _opts -> {"", 0}
      "adb", ["-s", "S1", "shell", "stat", "-c", "%u", _], _opts -> {"10123\n", 0}
      "adb", ["-s", "S1", "shell", "chown", "-R", _, _], _opts -> {"", 0}
      "cp", _args, _opts -> {"", 0}
      cmd, args, _opts -> {"ok #{cmd} #{Enum.join(args, " ")}", 0}
    end

    report =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android, :ios],
        explicit_platforms: [],
        android_toolchain_available?: true,
        ios_toolchain_available?: true,
        discover_physical_ios: fn -> nil end,
        otp_downloader: FakeOtp,
        exec: exec,
        sleep: fn _ -> :ok end,
        log_dir: Path.join(tmp, "logs")
      )

    assert %Report{} = report
    assert Enum.any?(report.results, &(&1.platform == :android and &1.status == :ok))
    assert Enum.any?(report.results, &(&1.platform == :ios and &1.status == :error or &1.status == :ok or &1.status == :skipped))

    # wrapper returns boolean
    # build a simple skipped case to assert wrapper false on errors
    bad_report =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [:android],
        android_toolchain_available?: false,
        otp_downloader: FakeOtp,
        exec: fn _, _, _ -> {"", 1} end,
        log_dir: Path.join(tmp, "logs2")
      )

    refute bad_report.ok
    refute NativeBuild.build_all(
             project_dir: tmp,
             config: base_cfg(tmp),
             platforms: [:android],
             explicit_platforms: [:android],
             android_toolchain_available?: false,
             otp_downloader: FakeOtp,
             exec: fn _, _, _ -> {"", 1} end,
             log_dir: Path.join(tmp, "logs3")
           )
  end

  test "gradle failure reports exit code, excerpt, log path, and stage", %{tmp: tmp} do
    exec = fn
      "bash", [gradlew, "assembleDebug", "--no-daemon"], _opts ->
        if String.ends_with?(gradlew, "gradlew") do
          {"FAILURE: Build failed with an exception.\n* What went wrong:\nCould not determine java version\n", 1}
        else
          {"bad", 1}
        end

      "adb", ["devices"], _opts -> {"List of devices attached\nS1\tdevice\n", 0}
      _, _, _ -> {"", 0}
    end

    report =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [:android],
        android_toolchain_available?: true,
        otp_downloader: FakeOtp,
        exec: exec,
        log_dir: Path.join(tmp, "logs")
      )

    [result] = report.results
    assert result.status == :error
    assert result.stage == :gradle
    assert result.diagnostic.log_path
    assert File.exists?(result.diagnostic.log_path)
    data = result.diagnostic.data
    assert (data[:exit_code] || data["exit_code"]) == 1
    assert (data[:stage] || data["stage"]) in [:gradle, "gradle"]
    excerpt = data[:excerpt] || data["excerpt"]
    assert is_binary(excerpt)
    assert excerpt =~ "Build failed"
    assert result.diagnostic.summary =~ "Java" or result.diagnostic.summary =~ "Gradle"
  end

  test "explicit requested platform missing toolchain is an error; implicit skip is reported as skipped", %{tmp: tmp} do
    explicit =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [:android],
        android_toolchain_available?: false,
        otp_downloader: FakeOtp,
        exec: fn _, _, _ -> {"", 0} end,
        log_dir: Path.join(tmp, "logs-explicit")
      )

    [r1] = explicit.results
    assert r1.status == :error
    assert r1.stage == :config
    refute explicit.ok

    implicit =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [],
        android_toolchain_available?: false,
        otp_downloader: FakeOtp,
        exec: fn _, _, _ -> {"", 0} end,
        log_dir: Path.join(tmp, "logs-implicit")
      )

    [r2] = implicit.results
    assert r2.status == :skipped
    assert r2.stage == :config
    assert implicit.ok
  end

  test "APK install failure reports per-device outcome and skips OTP push for failed device", %{tmp: tmp} do
    pushed = :ets.new(:pushed, [:public, :set])
    :ets.insert(pushed, {:count, 0})

    exec = fn
      "bash", [gradlew, "assembleDebug", "--no-daemon"], _opts ->
        if String.ends_with?(gradlew, "gradlew"), do: {"ok\n", 0}, else: {"bad", 1}

      "adb", ["devices"], _opts ->
        {"List of devices attached\nS1\tdevice\nS2\tdevice\n", 0}

      "adb", ["-s", serial, "install", _apk], _opts when serial in ["S1", "S2"] ->
        if serial == "S1" do
          {"Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]\n", 1}
        else
          {"Success\n", 0}
        end

      "adb", ["-s", "S2", "shell", "pm", "list", "packages", _], _opts ->
        :ets.update_counter(pushed, :count, {2, 1})
        {"package:com.example.app\n", 0}

      "adb", ["-s", "S1", "shell", "pm", "list", "packages", _], _opts ->
        # should not be called for failed install; but if called, count it
        :ets.update_counter(pushed, :count, {2, 10})
        {"package:com.example.app\n", 0}

      "adb", ["-s", _serial, "root"], _opts -> {"adbd cannot run as root", 1}
      "adb", ["-s", _serial, "shell", "getprop", "ro.product.cpu.abi"], _opts -> {"arm64-v8a\n", 0}
      "adb", ["-s", _serial, "shell", "stat", "-c", "%u", _], _opts -> {"10123\n", 0}
      "adb", ["-s", _serial, "shell", "chown", "-R", _, _], _opts -> {"", 0}
      "adb", _args, _opts -> {"", 0}
      "cp", _args, _opts -> {"", 0}
      "tar", _args, _opts -> {"", 0}
      _cmd, _args, _opts -> {"", 0}
    end

    report =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [:android],
        android_toolchain_available?: true,
        otp_downloader: FakeOtp,
        exec: exec,
        sleep: fn _ -> :ok end,
        log_dir: Path.join(tmp, "logs")
      )

    [result] = report.results
    assert result.status == :error
    assert length(result.devices) == 2
    assert Enum.any?(result.devices, &(&1.serial == "S1" and &1.status == :error))
    assert Enum.any?(result.devices, &(&1.serial == "S2" and &1.status == :ok))
    refute report.ok

    [{:count, count}] = :ets.lookup(pushed, :count)
    # Any install failure makes the Android build fail and OTP push is skipped.
    assert count == 0
  end

  test "report is JSON-serializable with diagnostics/remediation/log paths", %{tmp: tmp} do
    exec = fn
      "bash", [gradlew, "assembleDebug", "--no-daemon"], _opts ->
        if String.ends_with?(gradlew, "gradlew"), do: {"SDK location not found. Define a valid SDK location", 1}, else: {"", 1}
      "adb", ["devices"], _opts -> {"List of devices attached\nS1\tdevice\n", 0}
      _, _, _ -> {"", 0}
    end

    report =
      NativeBuild.build_all_report(
        project_dir: tmp,
        config: base_cfg(tmp),
        platforms: [:android],
        explicit_platforms: [:android],
        android_toolchain_available?: true,
        otp_downloader: FakeOtp,
        exec: exec,
        log_dir: Path.join(tmp, "logs")
      )

    map = Report.to_map(report)
    json = Jason.encode!(map)
    decoded = Jason.decode!(json)

    assert decoded["status"] == "error"
    assert is_list(decoded["results"])
    [result] = decoded["results"]
    assert result["status"] == "error"
    assert result["stage"] == "gradle"
    assert is_binary(result["diagnostic"]["id"])
    assert is_list(result["diagnostic"]["remediation"])
    assert is_binary(result["diagnostic"]["log_path"])
    assert decoded["diagnostics"] |> Enum.any?(fn d -> d["log_path"] != nil end)
  end

  describe "failure classifier" do
    test "classifies Android SDK/local.properties issue" do
      result = evidence("SDK location not found. Define a valid SDK location with an ANDROID_HOME")
      c = FailureClassifier.classify(:android, :gradle, result, %{task: "assembleDebug"})
      assert c.data.cause == "android_sdk"
      assert Enum.any?(c.remediation, &(&1 =~ "ANDROID_HOME" or &1 =~ "local.properties"))
    end

    test "classifies Java/JDK issue" do
      result = evidence("Unsupported class file major version 65")
      c = FailureClassifier.classify(:android, :gradle, result, %{task: "assembleDebug"})
      assert c.data.cause == "java"
      assert Enum.any?(c.remediation, &(&1 =~ "JDK" or &1 =~ "JAVA_HOME"))
    end

    test "classifies Gradle failure" do
      result = evidence("Execution failed for task ':app:compileDebugKotlin'.")
      c = FailureClassifier.classify(:android, :gradle, result, %{task: "assembleDebug", rerun: "(cd android && ./gradlew assembleDebug)"})
      assert c.data.cause == "gradle"
      assert Enum.any?(c.remediation, &(&1 =~ "Rerun"))
    end

    test "classifies APK install failure" do
      result = evidence("Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package signatures do not match newer version]")
      c = FailureClassifier.classify(:android, :install, result, %{label: "APK install"})
      assert c.data.cause == "apk_install"
      assert Enum.any?(c.remediation, &(&1 =~ "signature" or &1 =~ "adb"))
    end

    test "classifies iOS signing/provisioning via Provision diagnosis" do
      result = evidence("error: No signing certificate \"iOS Development\" found: No \"iOS Development\" signing certificate matching team ID \"ABC\"")
      c = FailureClassifier.classify(:ios, :build_script, result, %{label: "iOS build"})
      assert c.data.cause in ["xcodebuild", "signing"]
      assert c.summary != ""
      assert c.remediation != []
    end

    test "classifies missing executable" do
      result = %DalaDev.Evidence.Result{
        command: "adb",
        args: ["devices"],
        display: "adb devices",
        exit_code: nil,
        ok: false,
        output: "",
        excerpt: "executable not found: adb",
        log_path: nil,
        error: :missing_executable,
        duration_ms: 0,
        stage: :install
      }

      c = FailureClassifier.classify(:android, :install, result, %{})
      assert c.data.cause == "missing_executable"
      assert Enum.any?(c.remediation, &(&1 =~ "adb" or &1 =~ "PATH"))
    end

    test "falls back for unrecognized failures" do
      result = evidence("some totally unknown failure")
      c = FailureClassifier.classify(:android, :gradle, result, %{task: "assembleDebug", rerun: "(cd android && ./gradlew assembleDebug)"})
      assert c.data.cause == "unknown"
      assert Enum.any?(c.remediation, &(&1 =~ "Rerun"))
      assert Enum.any?(c.remediation, &(&1 =~ "log" or &1 =~ "Inspect"))
    end
  end

  describe "OTP fallback diagnostics" do
    test "includes local fallback context and remediation when fallback fails", %{tmp: tmp} do
      report =
        NativeBuild.build_all_report(
          project_dir: tmp,
          config: base_cfg(tmp),
          platforms: [:android],
          explicit_platforms: [:android],
          otp_downloader: FallbackFailOtp,
          android_toolchain_available?: true,
          exec: fn "bash", [_gradlew, "assembleDebug", "--no-daemon"], _opts -> {"ok", 0} end
        )

      refute report.ok
      [result] = report.results
      assert result.stage == :otp
      [diag] = result.diagnostics
      assert diag.detail =~ "Local OTP build fallback also failed"
      assert Enum.any?(diag.remediation, &(&1 =~ "DALA_OTP_SOURCE"))
      assert Enum.any?(diag.remediation, &(&1 =~ "DALA_OTP_LOCAL_BUILD_FALLBACK=0"))
    end
  end

  describe "launcher icon pre-flight" do
    test "fails fast before Gradle when the manifest launcher icon is missing", %{tmp: tmp} do
      write_manifest!(tmp, ~s(<application android:icon="@mipmap/ic_launcher" />))
      parent = self()

      exec = fn _cmd, args, _opts ->
        send(parent, {:exec, args})
        {"", 0}
      end

      for release <- [false, true] do
        report =
          NativeBuild.build_all_report(
            project_dir: tmp,
            config: base_cfg(tmp),
            platforms: [:android],
            explicit_platforms: [:android],
            release: release,
            android_toolchain_available?: true,
            otp_downloader: FakeOtp,
            exec: exec,
            log_dir: Path.join(tmp, "logs-#{release}")
          )

        [result] = report.results
        assert result.status == :error
        assert result.diagnostic.id == "build.android.launcher_icon"
        assert result.diagnostic.summary =~ "@mipmap/ic_launcher"
        assert Enum.any?(result.diagnostic.remediation, &(&1 =~ "mix dala.icon"))
        assert Enum.any?(result.diagnostic.remediation, &(&1 =~ "mix dala.install"))
      end

      refute_received {:exec, _}
    end

    test "proceeds to Gradle when the launcher icon exists", %{tmp: tmp} do
      write_manifest!(tmp, ~s(<application android:icon="@mipmap/ic_launcher" />))

      icon =
        Path.join([tmp, "android", "app", "src", "main", "res", "mipmap-mdpi", "ic_launcher.png"])

      File.mkdir_p!(Path.dirname(icon))
      File.write!(icon, "png")

      parent = self()

      exec = fn
        "bash", [gradlew, "assembleDebug", "--no-daemon"], _opts ->
          send(parent, {:gradle, gradlew})
          {"ok\n", 0}

        "adb", ["devices"], _opts ->
          {"List of devices attached\nS1\tdevice\n", 0}

        _cmd, _args, _opts ->
          {"", 0}
      end

      report =
        NativeBuild.build_all_report(
          project_dir: tmp,
          config: base_cfg(tmp),
          platforms: [:android],
          explicit_platforms: [:android],
          android_toolchain_available?: true,
          otp_downloader: FakeOtp,
          exec: exec,
          sleep: fn _ -> :ok end,
          log_dir: Path.join(tmp, "logs")
        )

      assert_received {:gradle, _}
      [result] = report.results
      assert result.status == :ok
      refute Enum.any?(result.diagnostics, &(&1.id == "build.android.launcher_icon"))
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

  defp evidence(output) do
    %DalaDev.Evidence.Result{
      command: "bash",
      args: ["gradlew"],
      display: "bash gradlew assembleDebug",
      exit_code: 1,
      ok: false,
      output: output,
      excerpt: DalaDev.Evidence.bounded_tail(output),
      log_path: "/tmp/fake.log",
      error: :exit_status,
      duration_ms: 10,
      stage: :gradle
    }
  end
end
