defmodule Mix.Tasks.Dala.FileLsTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :file_ls_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :file_ls_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :file_ls_task_hooks)
    end)

    :ok
  end

  test "run/1 lists files" do
    Application.put_env(:dala_dev, :file_ls_task_hooks, %{
      ls: fn path, _opts ->
        assert path == "data"
        {:ok, ["a.txt", "b.txt"]}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.FileLs.run(["data"]) end)
    assert output =~ "a.txt"
    assert output =~ "b.txt"
  end

  test "run/1 raises on error" do
    Application.put_env(:dala_dev, :file_ls_task_hooks, %{ls: fn _, _ -> {:error, "boom"} end})
    assert_raise Mix.Error, ~r/boom/, fn -> Mix.Tasks.Dala.FileLs.run([]) end
  end
end
