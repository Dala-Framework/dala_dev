defmodule Mix.Tasks.Dala.DoctorDoorsTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    cwd = File.cwd!()
    tmp = Path.join(System.tmp_dir!(), "dala_doctor_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)

    prev_cache = System.get_env("DALA_CACHE_DIR")
    prev_ah = System.get_env("ANDROID_HOME")
    prev_asr = System.get_env("ANDROID_SDK_ROOT")

    System.put_env("DALA_CACHE_DIR", Path.join(tmp, "cache"))
    System.put_env("ANDROID_HOME", Path.join(tmp, "sdk"))
    System.put_env("ANDROID_SDK_ROOT", Path.join(tmp, "sdk"))
    File.mkdir_p!(Path.join(tmp, "sdk"))

    on_exit(fn ->
      File.cd!(cwd)
      Process.delete(:dala_doctor_sys_cmd)
      Process.delete(:dala_doctor_find_exe)

      for {key, val} <- [
            {"DALA_CACHE_DIR", prev_cache},
            {"ANDROID_HOME", prev_ah},
            {"ANDROID_SDK_ROOT", prev_asr}
          ] do
        if val, do: System.put_env(key, val), else: System.delete_env(key)
      end

      File.rm_rf!(tmp)
    end)

    %{tmp: tmp}
  end

  defp make_healthy_project(tmp) do
    File.write!(
      Path.join(tmp, "mix.exs"),
      "defmodule X.MixProject do\n  def project, do: [app: :x]\nend\n"
    )

    File.write!(Path.join(tmp, "mix.lock"), "")
    File.mkdir_p!(Path.join(tmp, "deps/foo"))
    File.mkdir_p!(Path.join(tmp, "android"))
    File.write!(Path.join(tmp, "android/local.properties"), "sdk.dir=#{Path.join(tmp, "sdk")}\n")
    gradlew = Path.join(tmp, "android/gradlew")
    File.write!(gradlew, "#!/bin/sh\n")
    File.chmod!(gradlew, 0o755)
    File.mkdir_p!(Path.join(tmp, "ios"))
    File.write!(Path.join(tmp, "ios/build.sh"), "#!/bin/sh\n")

    File.mkdir_p!(Path.join(tmp, "_build/dev/lib/app/ebin"))
    File.write!(Path.join(tmp, "_build/dev/lib/app/ebin/foo.beam"), "beam")

    File.write!(Path.join(tmp, "dala.exs"), """
    import Config
    config :dala_dev,
      dala_dir: #{inspect(tmp)},
      elixir_lib: #{inspect(tmp)},
      bundle_id: "com.example.app"
    """)

    # OTP cache dirs (path derives from DALA_CACHE_DIR)
    android_cache = DalaDev.OtpDownloader.android_otp_dir()
    ios_sim_cache = DalaDev.OtpDownloader.ios_sim_otp_dir()

    for dir <- [android_cache, ios_sim_cache] do
      File.mkdir_p!(Path.join(dir, "erts-14.0/bin"))
    end

    android_bin = Path.join(android_cache, "erts-14.0/bin")

    for name <- ~w(erl_child_setup epmd inet_gethost) do
      path = Path.join(android_bin, name)
      File.write!(path, DalaDev.Test.AndroidElfFixtures.aligned_elf64())
      File.chmod!(path, 0o755)
    end

    # Android Rust readiness (beam + nif) for both required ABIs.
    for target <- ["aarch64-linux-android", "armv7-linux-androideabi"] do
      beam_path =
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

      File.mkdir_p!(Path.dirname(beam_path))
      File.write!(beam_path, "ok")

      nif_path = Path.join([tmp, "target", target, "release", "libdala_nif.a"])
      File.mkdir_p!(Path.dirname(nif_path))
      File.write!(nif_path, "ok")
    end

    nif_manifest = Path.join([tmp, "native", "dala_nif", "Cargo.toml"])
    File.mkdir_p!(Path.dirname(nif_manifest))
    File.write!(nif_manifest, "[package]\nname = \"dala_nif\"\nversion = \"0.0.0\"\n")
  end

  defp healthy_mocks(sim_json) do
    Process.put(:dala_doctor_find_exe, fn name -> "/usr/bin/#{name}" end)

    Process.put(:dala_doctor_sys_cmd, fn
      "epmd", ["-names"], _opts ->
        {"name app at 127.0.0.1:4369\n", 0}

      "xcodebuild", ["-version"], _opts ->
        {"Xcode 16.0\nBuild version 16A242d\n", 0}

      "/usr/bin/java", ["-version"], _opts ->
        {"openjdk version \"21.0.1\" 2023-10-17\n", 0}

      "adb", ["devices", "-l"], _opts ->
        {"List of devices attached\nS1\tdevice product:x model:Pixel_7\n", 0}

      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts ->
        {sim_json, 0}

      "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts ->
        {"", 1}

      _cmd, _args, _opts ->
        {"", 1}
    end)
  end

  test "all checks pass in a healthy mocked project", %{tmp: tmp} do
    make_healthy_project(tmp)
    File.cd!(tmp)

    sim_json =
      Jason.encode!(%{
        "devices" => %{
          "com.apple.CoreSimulator.SimRuntime.iOS-18-0" => [
            %{"name" => "iPhone 16", "udid" => "UDID-1", "state" => "Booted"}
          ]
        }
      })

    healthy_mocks(sim_json)

    output = capture_io(fn -> Mix.Tasks.Dala.Doctor.run([]) end)
    assert output =~ "All checks passed"
    assert output =~ "Pixel 7"
    assert output =~ "iPhone 16"
  end

  test "warn paths: missing tools, old jdk, port in use, unauthorized devices", %{tmp: tmp} do
    make_healthy_project(tmp)
    File.cd!(tmp)

    Process.put(:dala_doctor_find_exe, fn
      "mise" -> nil
      "asdf" -> "/usr/bin/asdf"
      "epmd" -> "/usr/bin/epmd"
      "java" -> "/usr/bin/java"
      "adb" -> "/usr/bin/adb"
      "xcrun" -> "/usr/bin/xcrun"
      "ideviceinfo" -> nil
      name -> "/usr/bin/#{name}"
    end)

    Process.put(:dala_doctor_sys_cmd, fn
      "epmd", ["-names"], _opts ->
        {"epmd: daemon not running", 1}

      "xcodebuild", ["-version"], _opts ->
        {"", 1}

      "/usr/bin/java", ["-version"], _opts ->
        {"openjdk version \"25\"\n", 0}

      "adb", ["devices", "-l"], _opts ->
        {"List of devices attached\nBAD1\tunauthorized usb:1\nOFF1\toffline\n", 0}

      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts ->
        {"not json", 0}

      "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts ->
        {"COMMAND PID USER\njava 4321 me\nchrome 999 me\n", 0}

      _cmd, _args, _opts ->
        {"", 1}
    end)

    output = capture_io(fn -> Mix.Tasks.Dala.Doctor.run([]) end)
    assert output =~ "warning"
    assert output =~ "not running"
    assert output =~ "JDK 25"
    assert output =~ "BAD1"
    assert output =~ "OFF1"
    assert output =~ "Port 4200"
  end

  test "failure paths raise after printing failures", %{tmp: tmp} do
    dir = Path.join(tmp, "empty")
    File.mkdir_p!(dir)
    File.cd!(dir)

    Process.put(:dala_doctor_find_exe, fn
      "mise" -> "/usr/bin/mise"
      "asdf" -> nil
      _ -> nil
    end)

    Process.put(:dala_doctor_sys_cmd, fn _cmd, _args, _opts -> {"failed", 1} end)

    assert_raise Mix.Error, ~r/check\(s\) failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Doctor.run([]) end)
    end
  end

  test "old Xcode and old JDK failure branches", %{tmp: tmp} do
    make_healthy_project(tmp)
    File.cd!(tmp)

    Process.put(:dala_doctor_find_exe, fn name -> "/usr/bin/#{name}" end)

    Process.put(:dala_doctor_sys_cmd, fn
      "epmd", ["-names"], _opts -> {"", 0}
      "xcodebuild", ["-version"], _opts -> {"Xcode 14.0\n", 0}
      "/usr/bin/java", ["-version"], _opts -> {"openjdk version \"11.0.1\"\n", 0}
      "adb", ["devices", "-l"], _opts -> {"List of devices attached\n", 0}
      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts -> {"", 1}
      "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts -> {"", 1}
      _cmd, _args, _opts -> {"", 1}
    end)

    assert_raise Mix.Error, ~r/check\(s\) failed/, fn ->
      output = capture_io(fn -> Mix.Tasks.Dala.Doctor.run([]) end)
      send(self(), {:out, output})
    end
  end

  test "adb devices failure branch", %{tmp: tmp} do
    make_healthy_project(tmp)
    File.cd!(tmp)

    Process.put(:dala_doctor_find_exe, fn name -> "/usr/bin/#{name}" end)

    Process.put(:dala_doctor_sys_cmd, fn
      "epmd", ["-names"], _opts -> {"", 0}
      "xcodebuild", ["-version"], _opts -> {"Xcode 16.0\n", 0}
      "/usr/bin/java", ["-version"], _opts -> {"openjdk version \"21\"\n", 0}
      "adb", ["devices", "-l"], _opts -> {"adb server failed", 1}
      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts -> {"", 1}
      "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts -> {"", 1}
      _cmd, _args, _opts -> {"", 1}
    end)

    assert_raise Mix.Error, ~r/check\(s\) failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Doctor.run([]) end)
    end
  end
end
