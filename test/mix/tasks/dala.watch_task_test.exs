defmodule Mix.Tasks.Dala.WatchTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :watch_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :watch_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :watch_task_hooks)
    end)

    :ok
  end

  test "run/1 does initial push and one loop iteration" do
    parent = self()
    sources = %{"lib/a.ex" => 1}

    Application.put_env(:dala_dev, :watch_task_hooks, %{
      connect: fn _ -> [:n1@host] end,
      recompile: fn ->
        send(parent, :recompiled)
        :ok
      end,
      push_all: fn _ -> {2, []} end,
      snapshot_sources: fn -> sources end,
      sleep: fn _ -> :ok end,
      once: true,
      node_connect: fn _ -> true end,
      snapshot_beams: fn -> %{} end,
      push_changed_detailed: fn _, _ -> {0, [], []} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Watch.run([]) end)
    assert output =~ "initial push: 2 module(s)"
    assert output =~ "Watching 1 source file(s)"
    assert_received :recompiled
  end

  test "run/1 handles no connected nodes" do
    Application.put_env(:dala_dev, :watch_task_hooks, %{
      connect: fn _ -> [] end,
      recompile: fn -> :ok end,
      push_all: fn _ -> {0, []} end,
      snapshot_sources: fn -> %{} end,
      sleep: fn _ -> :ok end,
      once: true,
      node_connect: fn _ -> false end,
      snapshot_beams: fn -> %{} end,
      push_changed_detailed: fn _, _ -> {0, [], []} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Watch.run([]) end)
    assert output =~ "none found" or output =~ "Watching 0"
  end

  test "run/1 reports changed files and push results" do
    # first snapshot returns old, second (in loop) returns changed
    call = :counters.new(1, [])

    Application.put_env(:dala_dev, :watch_task_hooks, %{
      connect: fn _ -> [:n1@host] end,
      recompile: fn -> :ok end,
      push_all: fn _ -> {0, []} end,
      snapshot_sources: fn ->
        n = :counters.get(call, 1)
        :counters.add(call, 1, 1)
        if n == 0, do: %{"lib/a.ex" => 1}, else: %{"lib/a.ex" => 2}
      end,
      sleep: fn _ -> :ok end,
      once: true,
      node_connect: fn _ -> true end,
      snapshot_beams: fn -> %{} end,
      push_changed_detailed: fn _, _ -> {1, [], [Foo]} end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Watch.run(["--debounce", "0", "--interval", "0"]) end)

    assert output =~ "file(s) changed" or output =~ "module(s)"
  end

  test "run/1 reports compile/no new beams and failures" do
    call = :counters.new(1, [])

    Application.put_env(:dala_dev, :watch_task_hooks, %{
      connect: fn _ -> [:n1@host] end,
      recompile: fn -> :ok end,
      push_all: fn _ -> {0, []} end,
      snapshot_sources: fn ->
        n = :counters.get(call, 1)
        :counters.add(call, 1, 1)
        if n == 0, do: %{"lib/a.ex" => 1}, else: %{"lib/a.ex" => 2}
      end,
      sleep: fn _ -> :ok end,
      once: true,
      node_connect: fn _ -> true end,
      snapshot_beams: fn -> %{} end,
      push_changed_detailed: fn _, _ -> {0, [{Foo, :bad}], []} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Watch.run([]) end)
    assert output =~ "Foo" or output =~ "bad" or output =~ "changed"
  end
end
