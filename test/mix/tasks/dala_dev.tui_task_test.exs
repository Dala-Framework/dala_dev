defmodule Mix.Tasks.DalaDev.TuiTaskTest do
  use ExUnit.Case, async: false

  setup do
    prev = Application.get_env(:dala_dev, :tui_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :tui_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :tui_task_hooks)
    end)

    :ok
  end

  test "run/1 ensures app started and launches tui" do
    parent = self()

    Application.put_env(:dala_dev, :tui_task_hooks, %{
      ensure_started: fn app ->
        send(parent, {:started, app})
        {:ok, []}
      end,
      explore: fn ->
        send(parent, :explored)
        :ok
      end
    })

    assert :ok = Mix.Tasks.DalaDev.Tui.run([])
    assert_receive {:started, :dala_dev}
    assert_receive :explored
  end
end
