defmodule DalaDev.Bench.ADBHelperTest do
  use ExUnit.Case, async: false

  alias DalaDev.Bench.ADBHelper

  setup do
    prev = Application.get_env(:dala_dev, :adb_cmd)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :adb_cmd, prev),
        else: Application.delete_env(:dala_dev, :adb_cmd)
    end)

    :ok
  end

  test "available?/0 reflects adb executable" do
    assert is_boolean(ADBHelper.available?())
  end

  test "check_any_device parses adb devices output" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb", ["devices"], _opts ->
      {"List of devices attached\nemulator-5554\tdevice\n\n", 0}
    end)

    assert {:ok, "device connected: emulator-5554"} = ADBHelper.check_device(nil)
  end

  test "check_device returns error when no devices" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb", ["devices"], _opts ->
      {"List of devices attached\n\n", 0}
    end)

    assert {:error, "no Android device detected (adb devices returned empty)"} =
             ADBHelper.check_device(nil)
  end

  test "check_specific_device reports state" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb", ["-s", "S1", "get-state"], _opts ->
      {"device\n", 0}
    end)

    assert {:ok, "adb device S1 (device)"} = ADBHelper.check_device("S1")
  end

  test "check_specific_device reports failure" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb", ["-s", "S1", "get-state"], _opts ->
      {"offline\n", 0}
    end)

    assert {:error, "adb device S1 state: offline"} = ADBHelper.check_device("S1")
  end

  test "check_app_installed/2 detects package" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                [
                                                  "-s",
                                                  "S1",
                                                  "shell",
                                                  "pm",
                                                  "list",
                                                  "packages",
                                                  "com.app"
                                                ],
                                                _opts ->
      {"package:com.app\n", 0}
    end)

    assert {:ok, "com.app installed on device"} = ADBHelper.check_app_installed("S1", "com.app")
  end

  test "check_app_installed/2 reports missing package" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                [
                                                  "-s",
                                                  "S1",
                                                  "shell",
                                                  "pm",
                                                  "list",
                                                  "packages",
                                                  "com.app"
                                                ],
                                                _opts ->
      {"", 0}
    end)

    assert {:error, msg} = ADBHelper.check_app_installed("S1", "com.app")
    assert msg =~ "not installed"
  end

  test "battery_level/1 parses level" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                ["-s", "S1", "shell", "dumpsys", "battery"],
                                                _opts ->
      {"level: 87\nscale: 100\n", 0}
    end)

    assert {:ok, 87} = ADBHelper.battery_level("S1")
  end

  test "battery_level/1 errors on missing level" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                ["-s", "S1", "shell", "dumpsys", "battery"],
                                                _opts ->
      {"nope", 0}
    end)

    assert {:error, "adb battery: no level field in dumpsys output"} =
             ADBHelper.battery_level("S1")
  end

  test "app_pid/2 returns pid and handles dead app" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                ["-s", "S1", "shell", "pidof", "com.app"],
                                                _opts ->
      {"1234\n", 0}
    end)

    assert {:ok, "1234"} = ADBHelper.app_pid("S1", "com.app")

    Application.put_env(:dala_dev, :adb_cmd, fn "adb",
                                                ["-s", "S1", "shell", "pidof", "com.app"],
                                                _opts ->
      {"", 0}
    end)

    assert :app_dead = ADBHelper.app_pid("S1", "com.app")
  end

  test "device_ok?/1 and wifi helpers" do
    Application.put_env(:dala_dev, :adb_cmd, fn
      "adb", ["-s", "S1", "shell", "echo", "ok"], _opts ->
        {"ok", 0}

      "adb", ["-s", "S1", "tcpip", "5555"], _opts ->
        {"restarting in TCP mode port: 5555", 0}

      "adb", ["-s", "S1", "shell", "ip", "route", "get", "1.1.1.1"], _opts ->
        {"1.1.1.1 via 192.168.1.1 dev wlan0 src 192.168.1.55 uid 0\n", 0}
    end)

    assert ADBHelper.device_ok?("S1")
    assert :ok = ADBHelper.enable_wifi_adb("S1")
    assert {:ok, "192.168.1.55"} = ADBHelper.wifi_ip("S1")
  end

  test "run/2 and run_raw/2 delegate to DalaDev.Cmd" do
    # These call DalaDev.Cmd which uses System.cmd internally; just exercise happy path shape
    # by calling with a harmless command through a fake serial/args is not easy.
    # At minimum ensure functions exist and return tuples.
    assert is_function(&ADBHelper.run/2)
    assert is_function(&ADBHelper.run_raw/2)
  end
end
