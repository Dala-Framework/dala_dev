defmodule DalaDev.Discovery.AndroidSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.Discovery.Android

  setup do
    on_exit(fn ->
      Process.delete(:dala_android_discovery_find_exe)
      Process.delete(:dala_android_discovery_adb)
      Process.delete(:dala_android_discovery_sys_cmd)
    end)

    :ok
  end

  test "list_devices returns [] when adb missing" do
    Process.put(:dala_android_discovery_find_exe, fn _ -> nil end)
    assert [] == Android.list_devices()
  end

  test "list_devices parses and enriches devices" do
    Process.put(:dala_android_discovery_find_exe, fn _ -> "/usr/bin/adb" end)

    Process.put(:dala_android_discovery_adb, fn
      ["devices", "-l"], _opts ->
        {:ok,
         "List of devices attached\nemulator-5554 device product:x\n192.168.1.5:5555 device\n"}

      ["-s", "emulator-5554", "shell", "getprop", "ro.product.model"], _opts ->
        {:ok, "sdk_gphone64\n"}

      ["-s", "emulator-5554", "shell", "getprop", "ro.build.version.release"], _opts ->
        {:ok, "14\n"}

      ["-s", "emulator-5554", "shell", "getprop", "ro.serialno"], _opts ->
        {:ok, "EMULATOR-SERIAL\n"}

      ["-s", "192.168.1.5:5555", "shell", "getprop", "ro.product.model"], _opts ->
        {:ok, "Pixel 7\n"}

      ["-s", "192.168.1.5:5555", "shell", "getprop", "ro.build.version.release"], _opts ->
        {:ok, "15\n"}

      ["-s", "192.168.1.5:5555", "shell", "getprop", "ro.serialno"], _opts ->
        {:ok, "ZY22CRLMWK\n"}

      ["-s", "192.168.1.5:5555", "shell", "ip", "route", "get", "1.1.1.1"], _opts ->
        {:ok, "1.1.1.1 via 192.168.1.1 dev wlan0 src 192.168.1.50 uid 0\n"}

      _args, _opts ->
        {:error, "unexpected"}
    end)

    devices = Android.list_devices()
    assert length(devices) == 2

    emu = Enum.find(devices, &(&1.serial == "emulator-5554"))
    assert emu.type == :emulator
    assert emu.name == "sdk_gphone64"
    assert emu.version == "Android 14"
    assert emu.host_ip == nil

    wifi = Enum.find(devices, &(&1.serial == "192.168.1.5:5555"))
    assert wifi.name == "Pixel 7"
    assert wifi.version == "Android 15"
    assert wifi.host_ip == "192.168.1.5"
    assert wifi.node == :"dala_dev_android_zy22crlmwk@127.0.0.1"
  end

  test "list_devices returns [] on adb error" do
    Process.put(:dala_android_discovery_find_exe, fn _ -> "/usr/bin/adb" end)
    Process.put(:dala_android_discovery_adb, fn _args, _opts -> {:error, "failed"} end)
    assert [] == Android.list_devices()
  end

  test "developer_mode returns enabled/disabled/unknown" do
    Process.put(:dala_android_discovery_adb, fn _args, _opts -> {:ok, "1\n"} end)
    assert Android.developer_mode("S1") == :enabled

    Process.put(:dala_android_discovery_adb, fn _args, _opts -> {:ok, "0\n"} end)
    assert Android.developer_mode("S1") == :disabled

    Process.put(:dala_android_discovery_adb, fn _args, _opts -> {:error, "nope"} end)
    assert Android.developer_mode("S1") == :unknown
  end

  test "restart_app issues force-stop, chcon, and am start commands" do
    parent = self()

    Process.put(:dala_android_discovery_adb, fn args, _opts ->
      send(parent, {:adb, args})
      {:ok, "ok"}
    end)

    assert {:ok, _} =
             Android.restart_app("S1", "com.example.app", ".MainActivity",
               dist_port: 9101,
               node_suffix: "abc"
             )

    assert_receive {:adb, ["-s", "S1", "shell", "am", "force-stop", "com.example.app"]}

    assert_receive {:adb,
                    [
                      "-s",
                      "S1",
                      "shell",
                      "chcon -hR $(stat -c %C /data/data/com.example.app/cache) /data/data/com.example.app/files/otp"
                    ]}

    assert_receive {:adb, start_args}
    assert "am" in start_args
    assert "start" in start_args
    assert "9101" in start_args
    assert "abc" in start_args
  end

  test "device_node_suffix uses hardware serial when available" do
    Process.put(:dala_android_discovery_sys_cmd, fn "adb", _args, _opts -> {"ZY22CRLMWK\n", 0} end)

    assert Android.device_node_suffix("10.0.0.5:5555") == "zy22crlmwk"
  end

  test "device_node_suffix falls back to adb id when getprop fails" do
    Process.put(:dala_android_discovery_sys_cmd, fn "adb", _args, _opts -> {"", 1} end)
    assert Android.device_node_suffix("emulator-5554") == "emulator_5554"
  end
end
