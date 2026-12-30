defmodule Mix.Tasks.Dala.DebugTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :debug_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :debug_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :debug_task_hooks)
    end)

    :ok
  end

  test "run/1 --eval uses hook" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      eval_remote: fn _node, "1+1" -> {:ok, 2} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--eval", "1+1"]) end)
    assert output =~ "Result"
  end

  test "run/1 --memory uses hook" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      memory_report: fn _ ->
        {:ok,
         %{node: :n1, total: 1, processes: 2, system: 3, atom: 4, binary: 5, code: 6, ets: 7}}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--memory"]) end)
    assert output =~ "Memory Report"
  end

  test "run/1 --tree uses hook" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      supervision_tree: fn _ ->
        {:ok, %{name: "Root", children: [%{name: "Child", children: []}]}}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--tree"]) end)
    assert output =~ "Supervision Tree"
  end

  test "run/1 --inspect uses hook and prints process info" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      inspect_process: fn _node, _target ->
        {:ok,
         %{
           pid: "<0.1.0>",
           status: :running,
           reductions: 10,
           heap_size: 100,
           memory: 200,
           current_function: "mod.fun/1",
           message_queue_len: 0,
           dictionary: [],
           state: nil
         }}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--inspect", "MyApp.Worker"]) end)
    assert output =~ "Inspecting" or output =~ "Process"
  end

  test "run/1 --trace uses hook" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      trace_messages: fn _node, _target, _opts -> {:ok, [%{type: :receive, message: :hello}]} end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Debug.run(["--trace", "MyApp.Worker", "--duration", "10"])
      end)

    assert output =~ "Tracing" or output =~ "messages"
  end

  test "run/1 --eval error path" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      eval_remote: fn _node, _code -> {:error, :bad} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--eval", "boom()"]) end)
    assert output =~ "Failed" or output =~ "boom"
  end

  test "run/1 --memory error path" do
    Application.put_env(:dala_dev, :debug_task_hooks, %{
      memory_report: fn _ -> {:error, :nope} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Debug.run(["--memory"]) end)
    assert output =~ "Failed" or output =~ "Memory"
  end
end
