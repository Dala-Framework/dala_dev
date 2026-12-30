defmodule DalaDev.DeployerSeamTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  alias DalaDev.Deployer

  setup do
    on_exit(fn ->
      Process.delete(:dala_android_discovery_find_exe)
      Process.delete(:dala_android_discovery_adb)
      Process.delete(:dala_android_discovery_sys_cmd)
      Process.delete(:dala_deploy_sys_cmd)
      Process.delete(:dala_deploy_adb_runner)
    end)

    :ok
  end

  defp fake_android_discovery(serial) do
    Process.put(:dala_android_discovery_find_exe, fn _ -> "/usr/bin/adb" end)

    Process.put(:dala_android_discovery_adb, fn
      ["devices", "-l"], _opts ->
        {:ok, "List of devices attached\n#{serial}\tdevice product:x\n"}

      ["-s", ^serial, "shell", "getprop", "ro.product.model"], _opts ->
        {:ok, "Pixel\n"}

      ["-s", ^serial, "shell", "getprop", "ro.build.version.release"], _opts ->
        {:ok, "15\n"}

      ["-s", ^serial, "shell", "getprop", "ro.serialno"], _opts ->
        {:ok, "HW-#{serial}\n"}

      ["-s", ^serial, "shell", "ip", "route", "get", "1.1.1.1"], _opts ->
        {:ok, "src 192.168.1.20\n"}

      _args, _opts ->
        {:ok, ""}
    end)

    Process.put(:dala_android_discovery_sys_cmd, fn "adb", _args, _opts ->
      {"HW-#{serial}\n", 0}
    end)
  end

  defp mock_android_deploy_success(serial) do
    pkg = DalaDev.Config.bundle_id()

    Process.put(:dala_deploy_sys_cmd, fn
      "adb", ["-s", ^serial, "shell", "pm", "list", "packages", ^pkg], _opts ->
        {"package:#{pkg}\n", 0}

      _cmd, _args, _opts ->
        {"", 0}
    end)

    Process.put(:dala_deploy_adb_runner, fn
      "adb", ["-s", ^serial, "shell", "cat " <> _], _opts ->
        {:ok, "{vsn,\"#{System.version()}\"}"}

      "adb", ["-s", ^serial, "root"], _opts ->
        {:ok, "already running as root"}

      "adb", _args, _opts ->
        {:ok, ""}
    end)
  end

  test "deploy_all succeeds on fake Android device via filesystem path" do
    fake_android_discovery("S1")
    mock_android_deploy_success("S1")

    out =
      capture_io(fn ->
        {deployed, failed} =
          Deployer.deploy_all(platforms: [:android], force_fs: true, restart: false)

        send(self(), {:result, deployed, failed})
      end)

    assert_received {:result, [device], []}
    assert device.serial == "S1"
    assert out =~ "pushing"
  end

  test "deploy_all reports failures when package missing" do
    fake_android_discovery("S2")
    Process.put(:dala_deploy_sys_cmd, fn "adb", _args, _opts -> {"", 0} end)
    Process.put(:dala_deploy_adb_runner, fn _cmd, _args, _opts -> {:ok, ""} end)

    capture_io(fn ->
      {deployed, failed} =
        Deployer.deploy_all(platforms: [:android], force_fs: true, restart: false)

      send(self(), {:result, deployed, failed})
    end)

    assert_received {:result, [], [failed_device]}
    assert failed_device.status == :error
    assert to_string(failed_device.error) =~ "not installed"
  end

  test "deploy_all filters by device id and reports unmatched id" do
    fake_android_discovery("S3")
    mock_android_deploy_success("S3")

    out =
      capture_io(fn ->
        Deployer.deploy_all(platforms: [:android], device: "NOPE", force_fs: true, restart: false)
      end)

    assert out =~ "No device matched"

    capture_io(fn ->
      {deployed, failed} =
        Deployer.deploy_all(platforms: [:android], device: "S3", force_fs: true, restart: false)

      send(self(), {:result, deployed, failed})
    end)

    assert_received {:result, [device], []}
    assert device.serial == "S3"
  end

  test "deploy_all with ios platform only skips android discovery" do
    fake_android_discovery("S4")

    Process.put(:dala_android_discovery_find_exe, fn _ ->
      raise "should not call android discovery"
    end)

    out =
      capture_io(fn ->
        {deployed, failed} =
          Deployer.deploy_all(platforms: [:ios], force_fs: true, restart: false)

        send(self(), {:result, deployed, failed})
      end)

    # No iOS devices in test env
    assert_received {:result, deployed, failed}
    assert is_list(deployed)
    assert is_list(failed)
    assert is_binary(out)
  end
end
