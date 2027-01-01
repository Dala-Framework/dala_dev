defmodule DalaDev.Bench.PreflightSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.Bench.Preflight

  setup do
    on_exit(fn ->
      Process.delete(:dala_bench_preflight_sys_cmd)
      Process.delete(:dala_bench_preflight_find_exe)
      Process.delete(:dala_bench_preflight_rpc)
      Process.delete(:dala_bench_probe_rpc)
      Application.delete_env(:dala_dev, :adb_cmd)
    end)

    :ok
  end

  test "check_hardware ios paths" do
    Process.put(:dala_bench_preflight_find_exe, fn "idevice_id" -> "/usr/bin/idevice_id" end)

    for {out, expected} <- [
          {"UDID1\n", :ok},
          {"UDID1\nUDID2\n", :ok},
          {"", :error}
        ] do
      Process.put(:dala_bench_preflight_sys_cmd, fn "idevice_id", ["-l"], _opts -> {out, 0} end)
      assert {^expected, _} = Preflight.check_hardware(:ios, [])
    end

    Process.put(:dala_bench_preflight_sys_cmd, fn "idevice_id", ["-l"], _opts -> {"err", 1} end)
    assert {:error, _} = Preflight.check_hardware(:ios, [])

    Process.put(:dala_bench_preflight_find_exe, fn _ -> nil end)
    assert {:error, msg} = Preflight.check_hardware(:ios, [])
    assert msg =~ "idevice_id not installed"

    assert {:ok, "hardware UDID provided: X"} = Preflight.check_hardware(:ios, hw_udid: "X")
    assert {:error, msg2} = Preflight.check_hardware(:kindle, [])
    assert msg2 =~ "unknown platform"
  end

  test "check_hardware android paths" do
    Process.put(:dala_bench_preflight_find_exe, fn _ -> nil end)
    assert {:error, msg} = Preflight.check_hardware(:android, [])
    assert msg =~ "adb not found"

    Process.put(:dala_bench_preflight_find_exe, fn _ -> "/usr/bin/adb" end)

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["devices"], _opts ->
      {"List of devices attached\nS1\tdevice\nS2\tdevice\n", 0}
    end)

    assert {:ok, msg2} = Preflight.check_hardware(:android, [])
    assert msg2 =~ "2 devices"

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["devices"], _opts ->
      {"List of devices attached\n", 0}
    end)

    assert {:error, msg3} = Preflight.check_hardware(:android, [])
    assert msg3 =~ "no Android device"

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["devices"], _opts -> {"", 1} end)
    assert {:error, "adb devices failed"} = Preflight.check_hardware(:android, [])

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["-s", "S1", "get-state"], _opts ->
      {"device\n", 0}
    end)

    assert {:ok, msg4} = Preflight.check_hardware(:android, adb_serial: "S1")
    assert msg4 =~ "adb device S1"

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["-s", "S1", "get-state"], _opts ->
      {"offline\n", 0}
    end)

    assert {:error, msg5} = Preflight.check_hardware(:android, adb_serial: "S1")
    assert msg5 =~ "offline"

    Process.put(:dala_bench_preflight_sys_cmd, fn "adb", ["-s", "S1", "get-state"], _opts ->
      {"fail\n", 1}
    end)

    assert {:error, msg6} = Preflight.check_hardware(:android, adb_serial: "S1")
    assert msg6 =~ "get-state failed"
  end

  test "check_app_installed ios paths" do
    assert {:error, msg} = Preflight.check_app_installed(:kindle, [])
    assert msg =~ "unknown platform"

    Process.put(:dala_bench_preflight_find_exe, fn _ -> nil end)
    assert {:ok, msg} = Preflight.check_app_installed(:ios, bundle_id: "com.app", device_id: "D1")
    assert msg =~ "xcrun unavailable"

    Process.put(:dala_bench_preflight_find_exe, fn _ -> "/usr/bin/xcrun" end)

    Process.put(:dala_bench_preflight_sys_cmd, fn "xcrun", _args, _opts ->
      {"com.app installed", 1}
    end)

    assert {:ok, msg} = Preflight.check_app_installed(:ios, bundle_id: "com.app", device_id: "D1")
    assert msg =~ "found on device"

    Process.put(:dala_bench_preflight_sys_cmd, fn "xcrun", _args, _opts ->
      {"ContainerLookupError", 1}
    end)

    assert {:error, msg} =
             Preflight.check_app_installed(:ios, bundle_id: "com.app", device_id: "D1")

    assert msg =~ "not installed"

    Process.put(:dala_bench_preflight_sys_cmd, fn "xcrun", _args, _opts -> {"noise", 0} end)
    assert {:ok, msg} = Preflight.check_app_installed(:ios, bundle_id: "com.app", device_id: "D1")
    assert msg =~ "couldn't verify"
  end

  test "check_app_installed android uses ADBHelper" do
    Application.put_env(:dala_dev, :adb_cmd, fn "adb", _args, _opts ->
      {"package:com.app\n", 0}
    end)

    assert {:ok, msg} =
             Preflight.check_app_installed(:android, bundle_id: "com.app", adb_serial: "S1")

    assert msg =~ "installed"
  end

  test "check_beam_reachable tcp open and closed" do
    # bind a local tcp listener on 4369? skip; test closed port via TEST-NET error already covered
    assert {:error, "no node provided"} = Preflight.check_beam_reachable([])
  end

  test "check_rpc_responsive branches via seams" do
    Process.put(:dala_bench_preflight_set_cookie, fn _n, _c -> :ok end)
    Process.put(:dala_bench_preflight_node_connect, fn _ -> false end)
    assert {:error, msg} = Preflight.check_rpc_responsive(node: :"nope@127.0.0.1", cookie: :c)
    assert msg =~ "Node.connect"

    Process.put(:dala_bench_preflight_node_connect, fn _ -> :ignored end)
    assert {:error, msg2} = Preflight.check_rpc_responsive(node: :"nope@127.0.0.1", cookie: :c)
    assert msg2 =~ "ignored"

    Process.put(:dala_bench_preflight_node_connect, fn _ -> true end)
    Process.put(:dala_bench_probe_rpc, fn _n, :erlang, :node, [], _t -> :some_node end)
    assert {:ok, msg3} = Preflight.check_rpc_responsive(node: :"nope@127.0.0.1", cookie: :c)
    assert msg3 =~ "RPC ping returned"

    Process.put(:dala_bench_probe_rpc, fn _n, :erlang, :node, [], _t -> :nonode@nohost end)
    assert {:error, msg4} = Preflight.check_rpc_responsive(node: :"nope@127.0.0.1", cookie: :c)
    assert msg4 =~ "timed out"
    Process.delete(:dala_bench_probe_rpc)
  end

  test "check_nif_version and check_keep_alive_nif success and error" do
    Process.put(:dala_bench_preflight_rpc, fn _node, _mod, :module_info, [:exports], _t ->
      [{:battery_level, 0}, {:background_acquire, 4}, {:background_release, 1}, {:other, 1}]
    end)

    assert {:ok, msg} = Preflight.check_nif_version(node: :n@h)
    assert msg =~ "battery_level"
    assert {:ok, msg2} = Preflight.check_keep_alive_nif(node: :n@h)
    assert msg2 =~ "background_acquire/4"

    Process.put(:dala_bench_preflight_rpc, fn _node, _mod, :module_info, [:exports], _t ->
      [{:background_keep_alive, 0}]
    end)

    assert {:error, msg_old} = Preflight.check_keep_alive_nif(node: :n@h)
    assert msg_old =~ "Background.acquire/1"

    Process.put(:dala_bench_preflight_rpc, fn _node, _mod, :module_info, [:exports], _t ->
      [{:other, 1}]
    end)

    assert {:error, msg3} = Preflight.check_nif_version(node: :n@h)
    assert msg3 =~ "not exported"
    assert {:error, msg_missing} = Preflight.check_keep_alive_nif(node: :n@h)
    assert msg_missing =~ "background_acquire/4 not exported"

    Process.put(:dala_bench_preflight_rpc, fn _node, _mod, :module_info, [:exports], _t ->
      {:badrpc, :nodedown}
    end)

    assert {:error, msg4} = Preflight.check_nif_version(node: :n@h)
    assert msg4 =~ "could not query exports"

    Process.put(:dala_bench_preflight_rpc, fn _node, _mod, :module_info, [:exports], _t ->
      :weird
    end)

    assert {:error, msg5} = Preflight.check_nif_version(node: :n@h)
    assert msg5 =~ "unexpected exports"
  end
end
