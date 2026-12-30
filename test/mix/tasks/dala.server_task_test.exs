defmodule Mix.Tasks.Dala.ServerTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :server_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :server_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :server_task_hooks)
    end)

    :ok
  end

  test "run/1 starts server with injected hooks and prints URLs" do
    parent = self()

    Application.put_env(:dala_dev, :server_task_hooks, %{
      ensure_deps: fn -> send(parent, :deps_ok) end,
      lan_ip: fn -> {192, 168, 1, 9} end,
      ensure_started: fn app ->
        send(parent, {:started, app})
        {:ok, []}
      end,
      start_supervisor: fn children, opts ->
        send(parent, {:supervisor, opts[:name], length(children)})
        {:ok, self()}
      end,
      attach_logger: fn -> send(parent, :logger_attached) end,
      open_browser: fn url -> send(parent, {:browser, url}) end,
      iex_started?: fn -> false end,
      sleep: fn -> send(parent, :slept) end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Server.run(["--port", "5050"]) end)

    assert output =~ "Dala Dev Server"
    assert output =~ "http://localhost:5050"
    assert output =~ "http://192.168.1.9:5050"
    assert_receive :deps_ok
    assert_receive {:started, :bandit}
    assert_receive {:started, :phoenix_live_view}
    assert_receive {:supervisor, DalaDev.Server.Supervisor, 8}
    assert_receive :logger_attached
    assert_receive {:browser, "http://localhost:5050"}
    assert_receive :slept
  end

  test "run/1 unlinks supervisor when iex is started" do
    sup = spawn(fn -> Process.sleep(5_000) end)
    Process.link(sup)

    Application.put_env(:dala_dev, :server_task_hooks, %{
      ensure_deps: fn -> :ok end,
      lan_ip: fn -> nil end,
      ensure_started: fn _ -> {:ok, []} end,
      start_supervisor: fn _children, _opts -> {:ok, sup} end,
      attach_logger: fn -> :ok end,
      open_browser: fn _ -> :ok end,
      iex_started?: fn -> true end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Server.run([]) end)

    assert output =~ "IEx ready"
    refute Process.info(self(), :links) |> elem(1) |> Enum.member?(sup)
    send(sup, :stop)
  end
end
