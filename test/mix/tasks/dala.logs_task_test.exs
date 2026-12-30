defmodule Mix.Tasks.Dala.LogsTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :logs_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :logs_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :logs_task_hooks)
    end)

    :ok
  end

  test "run/1 collects and displays logs" do
    Application.put_env(:dala_dev, :logs_task_hooks, %{
      collect: fn _ref, _opts ->
        {:ok, [%{ts: "now", node: :n1, level: :info, message: "hi", metadata: %{}}]}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Logs.run(["--last", "10"]) end)
    assert output =~ "hi"
    assert output =~ "Total: 1 entries"
  end

  test "run/1 displays jsonl format" do
    Application.put_env(:dala_dev, :logs_task_hooks, %{
      collect: fn _ref, _opts ->
        {:ok, [%{ts: "now", node: :n1, level: :info, message: "hi", metadata: %{}}]}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Logs.run(["--format", "jsonl"]) end)
    assert output =~ "\"message\":\"hi\""
  end

  test "run/1 displays csv format" do
    Application.put_env(:dala_dev, :logs_task_hooks, %{
      collect: fn _ref, _opts ->
        {:ok, [%{ts: "now", node: :n1, level: :info, message: "hi", metadata: %{a: 1}}]}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Logs.run(["--format", "csv"]) end)
    assert output =~ "ts,node,level,message,metadata"
    assert output =~ "hi"
  end

  test "run/1 saves logs" do
    parent = self()

    Application.put_env(:dala_dev, :logs_task_hooks, %{
      collect: fn _, _ -> {:ok, []} end,
      export: fn path, opts ->
        send(parent, {:export, path, opts})
        :ok
      end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Logs.run(["--save", "out.jsonl", "--format", "jsonl"]) end)

    assert output =~ "Logs saved to out.jsonl"
    assert_receive {:export, "out.jsonl", opts}
    assert opts[:format] == :jsonl
  end

  test "run/1 reports collect error" do
    Application.put_env(:dala_dev, :logs_task_hooks, %{collect: fn _, _ -> {:error, :nope} end})
    output = capture_io(fn -> Mix.Tasks.Dala.Logs.run([]) end)
    assert output =~ "Failed to collect logs"
  end
end
