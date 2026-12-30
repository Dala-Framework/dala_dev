defmodule Mix.Tasks.Dala.WebTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :web_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :web_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :web_task_hooks)
    end)

    :ok
  end

  test "run/1 starts web ui with injected hooks" do
    parent = self()

    Application.put_env(:dala_dev, :web_task_hooks, %{
      lan_ip: fn -> {10, 0, 0, 5} end,
      ensure_deps: fn -> send(parent, :deps_ok) end,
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
      render_qr: fn url -> "QR:#{url}" end,
      iex_started?: fn -> false end,
      sleep: fn -> send(parent, :slept) end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Web.run(["--port", "5051", "--no-browser"]) end)

    assert output =~ "Dala Web UI"
    assert output =~ "http://localhost:5051/dashboard"
    assert output =~ "LAN: http://10.0.0.5:5051"
    assert_receive :deps_ok
    assert_receive {:started, :bandit}
    assert_receive {:started, :phoenix_live_view}
    assert_receive {:started, :phoenix_pubsub}
    assert_receive {:supervisor, DalaDev.Server.Supervisor, 8}
    assert_receive :logger_attached
    refute_receive {:browser, _}
    assert_receive :slept
  end
end
