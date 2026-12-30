defmodule Mix.Tasks.Dala.ClipboardTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :clipboard_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :clipboard_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :clipboard_task_hooks)
    end)

    :ok
  end

  test "get and set" do
    Application.put_env(:dala_dev, :clipboard_task_hooks, %{
      get: fn _ -> {:ok, "hello"} end,
      put: fn text, _ -> {:ok, "set #{text}"} end
    })

    assert capture_io(fn -> Mix.Tasks.Dala.Clipboard.run(["get"]) end) =~ "hello"
    assert capture_io(fn -> Mix.Tasks.Dala.Clipboard.run(["set", "abc"]) end) =~ "set abc"
  end

  test "error and usage" do
    Application.put_env(:dala_dev, :clipboard_task_hooks, %{get: fn _ -> {:error, "nope"} end})
    assert capture_io(fn -> Mix.Tasks.Dala.Clipboard.run(["get"]) end) =~ "nope"
    assert_raise Mix.Error, ~r/Usage/, fn -> Mix.Tasks.Dala.Clipboard.run([]) end
  end
end
