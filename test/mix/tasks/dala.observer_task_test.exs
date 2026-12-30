defmodule Mix.Tasks.Dala.ObserverTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :observer_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :observer_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :observer_task_hooks)
    end)

    :ok
  end

  test "run/1 configures endpoint and starts with hooks" do
    parent = self()

    Application.put_env(:dala_dev, :observer_task_hooks, %{
      node_start: fn name, :shortnames ->
        send(parent, {:node_start, name})
        {:ok, self()}
      end,
      node_connect: fn node ->
        send(parent, {:connect, node})
        true
      end,
      ensure_started: fn app ->
        send(parent, {:started, app})
        {:ok, []}
      end,
      start_endpoint: fn ->
        send(parent, :endpoint_started)
        {:ok, self()}
      end,
      sleep: fn -> send(parent, :slept) end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Observer.run([
          "--port",
          "4041",
          "--name",
          "observer_test",
          "--node",
          "other@host"
        ])
      end)

    assert output =~ "Starting Dala Observer on http://localhost:4041/observer"
    assert output =~ "Initially observing: other@host"
    assert_receive {:node_start, :observer_test}
    assert_receive {:connect, :other@host}
    assert_receive {:started, :phoenix}
    assert_receive {:started, :phoenix_live_view}
    assert_receive {:started, :bandit}
    assert_receive :endpoint_started
    assert_receive :slept
  end
end
