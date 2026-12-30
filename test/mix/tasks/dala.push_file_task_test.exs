defmodule Mix.Tasks.Dala.PushFileTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :push_file_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :push_file_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :push_file_task_hooks)
    end)

    :ok
  end

  test "run/1 pushes via hook" do
    parent = self()

    Application.put_env(:dala_dev, :push_file_task_hooks, %{
      push: fn l, r, opts ->
        send(parent, {:push, l, r, opts})
        [{:ok, "ok"}]
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.PushFile.run(["local.txt", "remote.txt", "--on_conflict", "rename"])
      end)

    assert output =~ "Transferred to 1 device(s)"
    assert_receive {:push, "local.txt", "remote.txt", opts}
    assert opts[:on_conflict] == :rename
  end

  test "run/1 rejects bad conflict" do
    assert_raise Mix.Error, ~r/Invalid on_conflict mode/, fn ->
      Mix.Tasks.Dala.PushFile.run(["a", "b", "--on_conflict", "bad"])
    end
  end
end
