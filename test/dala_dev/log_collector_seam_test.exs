defmodule DalaDev.LogCollectorSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.LogCollector

  setup do
    on_exit(fn ->
      Process.delete(:dala_log_collector_sys_cmd)
      Process.delete(:dala_log_collector_find_exe)
      Process.delete(:dala_log_collector_adb)
    end)

    :ok
  end

  test "collect_android_logs success, device-not-found, adb error" do
    Process.put(:dala_log_collector_adb, fn
      ["devices"], _opts -> {:ok, "List of devices attached\nS1\tdevice\n"}
      ["-s", "S1" | _args], _opts -> {:ok, "logcat output\n"}
    end)

    assert {:ok, out} = LogCollector.collect_android_logs("S1", lines: 10)
    assert out =~ "logcat output"

    Process.put(:dala_log_collector_adb, fn ["devices"], _opts ->
      {:ok, "List of devices attached\n"}
    end)

    assert {:error, msg} = LogCollector.collect_android_logs("S1")
    assert msg =~ "Device not found"

    Process.put(:dala_log_collector_adb, fn _args, _opts -> {:error, "adb dead"} end)
    assert {:error, "adb dead"} = LogCollector.collect_android_logs("S1")
  end

  test "collect_android_logs without package skips -s filter" do
    parent = self()

    Process.put(:dala_log_collector_adb, fn
      ["devices"], _opts ->
        {:ok, "List of devices attached\nS1\tdevice\n"}

      ["-s", "S1" | args], _opts ->
        send(parent, {:args, args})
        {:ok, "ok"}
    end)

    # package: nil via opts
    assert {:ok, "ok"} = LogCollector.collect_android_logs("S1", package: nil)
    assert_received {:args, args}
    refute Enum.member?(args, "com.example")
  end

  test "collect_ios_sim_logs success and error" do
    Process.put(:dala_log_collector_sys_cmd, fn "xcrun", _args, _opts -> {"sim logs", 0} end)
    assert {:ok, "sim logs"} = LogCollector.collect_ios_sim_logs("UDID")

    Process.put(:dala_log_collector_sys_cmd, fn "xcrun", _args, _opts -> {"oops", 1} end)
    assert {:error, "oops"} = LogCollector.collect_ios_sim_logs("UDID")
  end

  test "collect_ios_device_logs handles missing tool and success/error" do
    Process.put(:dala_log_collector_find_exe, fn "idevicesyslog" -> nil end)
    assert {:error, msg} = LogCollector.collect_ios_device_logs("UDID")
    assert msg =~ "not found"

    Process.put(:dala_log_collector_find_exe, fn "idevicesyslog" -> "/usr/bin/idevicesyslog" end)

    Process.put(:dala_log_collector_sys_cmd, fn "idevicesyslog", _args, _opts ->
      {"dev logs", 0}
    end)

    assert {:ok, "dev logs"} = LogCollector.collect_ios_device_logs("UDID")

    Process.put(:dala_log_collector_sys_cmd, fn "idevicesyslog", _args, _opts -> {"bad", 1} end)
    assert {:error, "bad"} = LogCollector.collect_ios_device_logs("UDID")
  end

  test "filter_logs supports regex patterns" do
    logs = [
      %{ts: DateTime.utc_now(), node: :a@host, level: :info, message: "Hello World"},
      %{ts: DateTime.utc_now(), node: :a@host, level: :info, message: "Goodbye"}
    ]

    assert [%{message: "Hello World"}] = LogCollector.filter_logs(logs, pattern: ~r/hello/i)
  end

  test "stream_logs enumerates and halts when empty" do
    result = LogCollector.stream_logs([Node.self()], level: :info) |> Enum.to_list()
    assert is_list(result)
  end

  test "collect_logs handles device node and list" do
    assert {:ok, _} =
             LogCollector.collect_logs(%DalaDev.Device{
               platform: :android,
               serial: "S",
               node: :n@h
             })

    assert {:ok, _} = LogCollector.collect_logs(:unreachable@h)
  end
end
