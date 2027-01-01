defmodule DalaDev.Bench.ProbeSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.Bench.Probe

  setup do
    on_exit(fn ->
      Process.delete(:dala_bench_probe_sys_cmd)
      Process.delete(:dala_bench_probe_find_exe)
    end)

    :ok
  end

  test "snapshot ios gets USB battery and app running from ideviceinfo/devicectl" do
    Process.put(:dala_bench_probe_find_exe, fn _ -> "/usr/bin/tool" end)

    Process.put(:dala_bench_probe_sys_cmd, fn
      "ideviceinfo", _args, _opts ->
        {"88\n", 0}

      "xcrun",
      ["devicectl", "device", "info", "processes", "--device", "D1", "--pid", "123"],
      _opts ->
        {"123 some-process\n", 0}
    end)

    p = Probe.snapshot(platform: :ios, hw_udid: "H1", device_id: "D1", app_pid: 123)
    assert p.battery_pct == 88
    assert p.reason == nil
    assert p.usb == :usb_ok
    assert p.app_process == :app_running
  end

  test "snapshot ios handles ideviceinfo missing, failure, and app dead" do
    Process.put(:dala_bench_probe_find_exe, fn
      "ideviceinfo" -> nil
      "xcrun" -> "/usr/bin/xcrun"
    end)

    Process.put(:dala_bench_probe_sys_cmd, fn
      "xcrun", _args, _opts -> {"", 1}
    end)

    p = Probe.snapshot(platform: :ios, hw_udid: "H1", device_id: "D1", app_pid: 123)
    assert p.battery_pct == nil
    assert p.usb == :no_usb
    assert p.reason == nil
    assert p.app_process == :app_dead
  end

  test "snapshot ios reports ideviceinfo failure reasons" do
    Process.put(:dala_bench_probe_find_exe, fn _ -> "/usr/bin/tool" end)

    Process.put(:dala_bench_probe_sys_cmd, fn "ideviceinfo", _args, _opts ->
      {"not found\n", 1}
    end)

    p = Probe.snapshot(platform: :ios, hw_udid: "H1")
    assert p.usb == :usb_failed
    assert p.reason =~ "ideviceinfo"

    Process.put(:dala_bench_probe_sys_cmd, fn "ideviceinfo", _args, _opts -> {"abc\n", 0} end)
    p2 = Probe.snapshot(platform: :ios, hw_udid: "H1")
    assert p2.usb == :usb_failed
    assert p2.reason =~ "unparsed"

    Process.put(:dala_bench_probe_sys_cmd, fn "ideviceinfo", _args, _opts -> raise "boom" end)
    p3 = Probe.snapshot(platform: :ios, hw_udid: "H1")
    assert p3.usb == :usb_failed
    assert p3.reason =~ "raised"
  end

  test "snapshot android gets USB battery and app process from adb" do
    Process.put(:dala_bench_probe_find_exe, fn _ -> "/usr/bin/adb" end)

    Process.put(:dala_bench_probe_sys_cmd, fn
      "adb", ["-s", "S1", "shell", "dumpsys", "battery"], _opts ->
        {"Current Battery Service state:\n  level: 73\n", 0}

      "adb", ["-s", "S1", "shell", "pidof", "com.app"], _opts ->
        {"4321\n", 0}
    end)

    p = Probe.snapshot(platform: :android, adb_serial: "S1", bundle_id: "com.app")
    assert p.battery_pct == 73
    assert p.usb == :usb_ok
    assert p.app_process == :app_running
  end

  test "snapshot android handles adb missing, bad battery, and dead app" do
    Process.put(:dala_bench_probe_find_exe, fn _ -> nil end)
    p = Probe.snapshot(platform: :android, adb_serial: "S1", bundle_id: "com.app")
    assert p.usb == :no_usb
    assert p.app_process == :app_unknown

    Process.put(:dala_bench_probe_find_exe, fn _ -> "/usr/bin/adb" end)

    Process.put(:dala_bench_probe_sys_cmd, fn
      "adb", ["-s", "S1", "shell", "dumpsys", "battery"], _opts -> {"  level: 999\n", 0}
      "adb", ["-s", "S1", "shell", "pidof", "com.app"], _opts -> {"", 0}
    end)

    p2 = Probe.snapshot(platform: :android, adb_serial: "S1", bundle_id: "com.app")
    assert p2.reason =~ "bad level value"
    assert p2.app_process == :app_dead

    Process.put(:dala_bench_probe_sys_cmd, fn
      "adb", ["-s", "S1", "shell", "dumpsys", "battery"], _opts -> {"no level", 0}
      "adb", ["-s", "S1", "shell", "pidof", "com.app"], _opts -> {"abc", 0}
    end)

    p3 = Probe.snapshot(platform: :android, adb_serial: "S1", bundle_id: "com.app")
    assert p3.reason =~ "no level field"
    assert p3.app_process == :app_dead

    Process.put(:dala_bench_probe_sys_cmd, fn _cmd, _args, _opts -> raise "adb exploded" end)
    p4 = Probe.snapshot(platform: :android, adb_serial: "S1", bundle_id: "com.app")
    assert p4.reason =~ "raised"
  end

  test "snapshot unknown platform and unreachable node" do
    p = Probe.snapshot(platform: :other)
    assert p.usb == :no_usb
    assert p.app_process == :app_unknown
    assert p.reachability == :unreachable
    assert p.screen == :unknown

    assert :unreachable == Probe.probe_reachability(nil, "127.0.0.1", 10, 10)
    assert :unreachable == Probe.probe_reachability(:n@h, nil, 10, 10)
    refute Probe.tcp_open?(nil, 4369, 10)
  end

  test "reachability helper predicates" do
    refute Probe.dist_connected?(:"nope@127.0.0.1")

    if Node.alive?() do
      assert Probe.rpc_responsive?(Node.self(), 100)
    else
      refute Probe.rpc_responsive?(Node.self(), 100)
    end

    refute Probe.rpc_responsive?(:"nope@127.0.0.1", 50)
  end

  test "snapshot derives host from node and formats" do
    # host derived from node; node unreachable (no dist) -> still returns struct
    p = Probe.snapshot(platform: :ios, node: :"app@127.0.0.1")
    assert is_binary(p.reachability) or is_atom(p.reachability)
    assert is_binary(Probe.format(p))
  end
end
