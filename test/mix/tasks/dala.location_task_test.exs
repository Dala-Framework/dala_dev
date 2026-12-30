defmodule Mix.Tasks.Dala.LocationTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :location_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :location_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :location_task_hooks)
    end)

    :ok
  end

  test "set/reset/invalid" do
    Application.put_env(:dala_dev, :location_task_hooks, %{
      set: fn lat, lng, _ -> {:ok, "ok #{lat},#{lng}"} end,
      clear: fn _ -> {:ok, "cleared"} end
    })

    assert capture_io(fn -> Mix.Tasks.Dala.Location.run(["set", "21.0,105.0"]) end) =~
             "ok 21.0,105.0"

    assert capture_io(fn -> Mix.Tasks.Dala.Location.run(["reset"]) end) =~ "cleared"
    assert capture_io(fn -> Mix.Tasks.Dala.Location.run(["set", "bad"]) end) =~ "expected"
  end

  test "usage" do
    assert_raise Mix.Error, ~r/Usage/, fn -> Mix.Tasks.Dala.Location.run([]) end
  end
end
