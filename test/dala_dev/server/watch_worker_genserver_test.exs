defmodule DalaDev.Server.WatchWorkerGenserverTest do
  use ExUnit.Case, async: false

  alias DalaDev.Server.WatchWorker

  setup do
    case start_supervised({Phoenix.PubSub, name: DalaDev.PubSub}) do
      {:ok, _} -> :ok
      {:error, {:already_started, _}} -> :ok
      other -> other
    end

    start_supervised!(WatchWorker)
    :ok
  end

  test "status reports initial state and subscribe works" do
    assert %{watching: false, nodes: [], last_push: nil} = WatchWorker.status()
    assert :ok = WatchWorker.subscribe()
  end

  test "stop broadcasts idle and is idempotent" do
    assert :ok = WatchWorker.stop_watching()
    assert :ok = WatchWorker.stop_watching()
    assert %{watching: false} = WatchWorker.status()
  end

  test "tick while not watching is ignored" do
    send(WatchWorker, :tick)
    Process.sleep(10)
    assert %{watching: false} = WatchWorker.status()
  end

  test "subscribe receives stop broadcast" do
    WatchWorker.subscribe()
    WatchWorker.stop_watching()
    assert_receive {:watch_status, :idle}
  end
end
