defmodule DalaDev.Deploy.AndroidTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Android
  alias DalaDev.Device

  setup do
    # default: package not installed
    Process.put(:dala_deploy_sys_cmd, fn _cmd, _args, _opts -> {"", 0} end)
    Process.put(:dala_deploy_adb_runner, fn _cmd, _args, _opts -> {:ok, ""} end)

    on_exit(fn ->
      Process.delete(:dala_deploy_sys_cmd)
      Process.delete(:dala_deploy_adb_runner)
    end)

    :ok
  end

  test "deploy returns error when package is not installed" do
    device = %Device{platform: :android, name: "Pixel", serial: "FAKE123", status: :connected}

    assert {:error, msg} = Android.deploy(device, [], restart: false)
    assert msg =~ "not installed"
    assert msg =~ "Pixel"
  end

  test "deploy succeeds on rooted device when package installed and erts present" do
    # pm list packages shows package
    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", "S1", "shell", "pm", "list", "packages", pkg], _opts ->
        {"package:#{pkg}\n", 0}

      "adb", _args, _opts ->
        {"", 0}

      "cp", _args, _opts ->
        {"", 0}

      "tar", _args, _opts ->
        {"", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", "S1", "shell", cmd], _opts when is_binary(cmd) ->
        cond do
          String.contains?(cmd, "erl_child_setup") ->
            {:ok, "/data/data/pkg/files/otp/erts-14/bin/erl_child_setup\n"}

          String.contains?(cmd, "cat") and String.contains?(cmd, "elixir.app") ->
            {:ok, "{vsn,\"#{System.version()}\"}"}

          true ->
            {:ok, ""}
        end

      "adb", ["-s", "S1", "root"], _opts ->
        {:ok, "restarting adbd as root"}

      "adb", _args, _opts ->
        {:ok, ""}
    end)

    device = %Device{platform: :android, name: "Pixel", serial: "S1", status: :connected}
    assert {:ok, ^device} = Android.deploy(device, [], restart: false)
  end

  test "deploy returns error when ERTS is missing" do
    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", "S2", "shell", "pm", "list", "packages", pkg], _opts ->
        {"package:#{pkg}\n", 0}

      "adb", _args, _opts ->
        {"", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", "S2", "shell", cmd], _opts when is_binary(cmd) ->
        if String.contains?(cmd, "erl_child_setup") do
          {:ok, "ls: /data/data/.../erts-*/bin/erl_child_setup: No such file or directory"}
        else
          {:ok, ""}
        end

      _cmd, _args, _opts ->
        {:ok, ""}
    end)

    device = %Device{platform: :android, name: "Pixel", serial: "S2", status: :connected}
    assert {:error, msg} = Android.deploy(device, [], restart: false)
    assert msg =~ "OTP runtime missing"
  end

  test "deploy syncs mismatched Elixir stdlib on rooted device and writes beam flags" do
    beam_dir =
      Path.join(System.tmp_dir!(), "dala_and_beams_#{System.unique_integer([:positive])}")

    File.mkdir_p!(beam_dir)
    File.write!(Path.join(beam_dir, "x.beam"), "beam")
    on_exit(fn -> File.rm_rf(beam_dir) end)

    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", "R1", "shell", "pm", "list", "packages", pkg], _opts ->
        {"package:#{pkg}\n", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", "R1", "shell", "cat " <> _], _opts -> {:ok, "{vsn,\"0.0.1-old\"}"}
      "adb", ["-s", "R1", "root"], _opts -> {:ok, "restarting adbd as root"}
      "adb", _args, _opts -> {:ok, ""}
    end)

    device = %Device{platform: :android, name: "Emu", serial: "R1", status: :connected}

    assert {:ok, ^device} =
             Android.deploy(device, [beam_dir], restart: false, beam_flags: "+K true")
  end

  test "deploy syncs mismatched Elixir stdlib on non-rooted device and restarts" do
    beam_dir =
      Path.join(System.tmp_dir!(), "dala_and_beams2_#{System.unique_integer([:positive])}")

    File.mkdir_p!(beam_dir)
    File.write!(Path.join(beam_dir, "x.beam"), "beam")
    on_exit(fn -> File.rm_rf(beam_dir) end)

    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", "N1", "shell", "pm", "list", "packages", pkg], _opts ->
        {"package:#{pkg}\n", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", "N1", "shell", "cat " <> _], _opts -> {:ok, "{vsn,\"0.0.1-old\"}"}
      "adb", ["-s", "N1", "root"], _opts -> {:ok, "adbd cannot run as root in production builds"}
      "adb", _args, _opts -> {:ok, ""}
    end)

    Process.put(:dala_android_discovery_sys_cmd, fn "adb", _args, _opts -> {"HW123\n", 0} end)

    device = %Device{platform: :android, name: "Phone", serial: "N1", status: :connected}
    assert {:ok, ^device} = Android.deploy(device, [beam_dir], restart: true, dist_port: 9105)
  after
    Process.delete(:dala_android_discovery_sys_cmd)
  end

  test "deploy returns error when beam push fails on rooted device" do
    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", "E1", "shell", "pm", "list", "packages", pkg], _opts ->
        {"package:#{pkg}\n", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", "E1", "root"], _opts -> {:ok, "restarting"}
      "adb", ["-s", "E1", "shell", "cat " <> _], _opts -> {:ok, "{vsn,\"#{System.version()}\"}"}
      "adb", ["-s", "E1", "push", _local, _remote], _opts -> {:error, "push boom"}
      "adb", _args, _opts -> {:ok, ""}
    end)

    device = %Device{platform: :android, name: "E", serial: "E1", status: :connected}
    assert {:error, msg} = Android.deploy(device, ["/tmp"], restart: false)
    assert msg =~ "push failed"
  end
end
