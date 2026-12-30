defmodule Mix.Tasks.Dala.TraceTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :trace_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :trace_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :trace_task_hooks)
    end)

    :ok
  end

  test "run/1 traces and prints events" do
    parent = self()

    Application.put_env(:dala_dev, :trace_task_hooks, %{
      start_trace: fn nodes, opts ->
        send(parent, {:start, nodes, opts})
        {:ok, :t1}
      end,
      sleep: fn ms ->
        send(parent, {:sleep, ms})
        :ok
      end,
      get_events: fn :t1 -> [%{type: :call, module: M, function: :f, pid: "<0.1.0>"}] end,
      stop_trace: fn :t1 ->
        send(parent, :stopped)
        :ok
      end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Trace.run(["--modules", "Foo,Bar", "--duration", "1"]) end)

    assert output =~ "Trace started"
    assert output =~ "Collected 1 trace events"
    assert_receive {:start, [:all], opts}
    assert opts[:modules] == [:Foo, :Bar]
    assert_receive {:sleep, 1000}
    assert_receive :stopped
  end

  test "run/1 exports trace" do
    Application.put_env(:dala_dev, :trace_task_hooks, %{
      start_trace: fn _, _ -> {:ok, :t2} end,
      sleep: fn _ -> :ok end,
      get_events: fn :t2 -> [] end,
      export: fn :t2, "out.json" -> :ok end,
      stop_trace: fn :t2 -> :ok end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Trace.run(["--export", "out.json", "--duration", "0"]) end)

    assert output =~ "Exported to: out.json"
  end
end
