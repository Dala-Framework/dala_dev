defmodule Mix.Tasks.Dala.PushTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :push_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :push_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :push_task_hooks)
    end)

    :ok
  end

  test "run/1 reports when no nodes connected" do
    Application.put_env(:dala_dev, :push_task_hooks, %{
      snapshot_beams: fn -> %{} end,
      compile: fn -> :ok end,
      connect: fn _ -> [] end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Push.run([]) end)
    assert output =~ "No running nodes found"
  end

  test "run/1 pushes changed modules" do
    parent = self()

    Application.put_env(:dala_dev, :push_task_hooks, %{
      snapshot_beams: fn -> %{a: 1} end,
      compile: fn -> send(parent, :compiled) end,
      connect: fn _ -> [:n1@host] end,
      push_changed_detailed: fn nodes, snap ->
        send(parent, {:changed, nodes, snap})
        {2, [], [Foo, Bar]}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Push.run([]) end)
    assert output =~ "2 module(s) pushed"
    assert_receive :compiled
    assert_receive {:changed, [:n1@host], %{a: 1}}
  end

  test "run/1 --all pushes all" do
    Application.put_env(:dala_dev, :push_task_hooks, %{
      snapshot_beams: fn -> %{} end,
      compile: fn -> :ok end,
      connect: fn _ -> [:n1@host] end,
      push_all: fn _ -> {3, [{Bad, :boom}]} end,
      recovery_guidance: fn _ -> ["fix it"] end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Push.run(["--all"]) end)
    assert output =~ "3 module(s) pushed"
    assert output =~ "Bad"
    assert output =~ "fix it"
  end
end
