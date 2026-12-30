defmodule Mix.Tasks.Dala.PortTaskTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  alias Mix.Tasks.Dala.Port

  test "entry_json/1 formats entry" do
    entry = %{
      device: "emu",
      id: "5554",
      kind: :dist,
      port: 9100,
      node: :"a@127.0.0.1",
      pids: [1, 2]
    }

    json = Port.entry_json(entry)
    assert json.device == "emu"
    assert json.kind == "dist"
    assert json.listening_pids == [1, 2]
  end

  test "report/2 prints table and handles empty" do
    output = capture_io(fn -> Port.report([], []) end)
    assert output =~ "No devices connected"

    entries = [%{device: "emu", id: "5554", kind: :dist, port: 9100, node: nil, pids: []}]
    output = capture_io(fn -> Port.report(entries, []) end)
    assert output =~ "emu"
    assert output =~ "9100"
  end

  test "report/2 json mode" do
    entries = [%{device: "emu", id: "5554", kind: :dist, port: 9100, node: nil, pids: []}]
    output = capture_io(fn -> Port.report(entries, json: true) end)
    assert output =~ "\"ports\""
    assert output =~ "\"device\":\"emu\""
  end
end

defmodule Mix.Tasks.Dala.PortTaskRunTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :port_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :port_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :port_task_hooks)
    end)

    :ok
  end

  test "run/1 prints json from hook" do
    Application.put_env(:dala_dev, :port_task_hooks, %{
      port_map: fn -> [%{device: "emu", id: "5554", kind: :dist, port: 9100, node: nil}] end,
      listeners_on: fn _ -> [] end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Port.run(["--json"]) end)
    assert output =~ "\"ports\""
  end
end
