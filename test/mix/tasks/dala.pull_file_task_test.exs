defmodule Mix.Tasks.Dala.PullFileTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :pull_file_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :pull_file_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :pull_file_task_hooks)
    end)

    :ok
  end

  test "run/1 pulls via injected hook" do
    parent = self()

    Application.put_env(:dala_dev, :pull_file_task_hooks, %{
      pull: fn remote, local, opts ->
        send(parent, {:pull, remote, local, opts})
        [{:ok, "ok"}]
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.PullFile.run([
          "data.json",
          "./data.json",
          "--device",
          "D1",
          "--on_conflict",
          "skip",
          "--progress"
        ])
      end)

    assert output =~ "Transferred from 1 device(s)"
    assert_receive {:pull, "data.json", "./data.json", opts}
    assert opts[:device] == "D1"
    assert opts[:on_conflict] == :skip
    assert opts[:progress] == true
  end

  test "run/1 validates conflict mode" do
    assert_raise Mix.Error, ~r/Invalid on_conflict mode/, fn ->
      Mix.Tasks.Dala.PullFile.run(["a", "b", "--on_conflict", "wat"])
    end
  end
end
