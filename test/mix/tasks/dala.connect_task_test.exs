defmodule Mix.Tasks.Dala.ConnectTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :connect_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :connect_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :connect_task_hooks)
    end)

    :ok
  end

  test "run/1 reports when no nodes connected" do
    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _ -> {[], []} end
    })

    output =
      capture_io(fn ->
        assert_raise Mix.Error, ~r/No nodes connected/, fn ->
          Mix.Tasks.Dala.Connect.run([])
        end
      end)

    assert output =~ "No nodes connected"
  end

  test "run/1 --no-iex prints nodes" do
    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _ -> {[%{node: :"a@127.0.0.1"}], []} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Connect.run(["--no-iex"]) end)
    assert output =~ "Nodes ready"
    assert output =~ "a@127.0.0.1"
  end

  test "run/1 starts iex path with hooks" do
    parent = self()

    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> send(parent, :config) end,
      connect_all: fn _ -> {[%{node: :"a@127.0.0.1"}], []} end,
      node_start: fn _name, _type ->
        send(parent, :node_started)
        {:ok, self()}
      end,
      iex_start: fn -> send(parent, :iex_started) end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Connect.run([]) end)
    assert output =~ "Starting IEx"
    assert_receive :config
    # node may already be alive in test; just ensure iex hook called
    assert_receive :iex_started
  end
end
