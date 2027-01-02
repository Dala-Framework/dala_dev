defmodule Mix.Tasks.Dala.ConnectTest do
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

  test "default_iex_start skips when IEx is already started" do
    starter = fn -> raise "should not start IEx" end

    assert :ok == Mix.Tasks.Dala.Connect.default_iex_start(started?: true, start_fun: starter)
  end

  test "default_iex_start gives actionable guidance when IEx.start/0 is unavailable" do
    output =
      capture_io(fn ->
        assert :ok ==
                 Mix.Tasks.Dala.Connect.default_iex_start(
                   started?: false,
                   start_fun: fn ->
                     raise UndefinedFunctionError,
                       module: IEx,
                       function: :start,
                       arity: 0
                   end
                 )
      end)

    assert output =~ "iex -S mix dala.connect"
  end

  test "run/1 preserves iex_start hook when devices connect" do
    parent = self()

    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _opts -> {[%{node: :"app@127.0.0.1"}], []} end,
      node_start: fn _name, _type -> {:ok, self()} end,
      iex_start: fn -> send(parent, :iex_started) end
    })

    capture_io(fn -> Mix.Tasks.Dala.Connect.run([]) end)

    assert_received :iex_started
  end

  test "run/1 does not invoke iex handoff with --no-iex" do
    parent = self()

    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _opts -> {[%{node: :"app@127.0.0.1"}], []} end,
      iex_start: fn -> send(parent, :iex_started) end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Connect.run(["--no-iex"]) end)

    refute_received :iex_started
    assert output =~ "app@127.0.0.1"
  end

  test "run/1 does not crash when IEx is already started (default handoff)" do
    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _opts -> {[%{node: :"app@127.0.0.1"}], []} end,
      node_start: fn _name, _type -> {:ok, self()} end,
      iex_started?: fn -> true end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Connect.run([]) end)

    assert output =~ "Starting IEx"
  end

  test "run/1 validates --timeout and --name" do
    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all: fn _ -> {[], []} end
    })

    assert_raise Mix.Error, ~r/Invalid --timeout/, fn ->
      Mix.Tasks.Dala.Connect.run(["--timeout", "0", "--no-iex"])
    end

    assert_raise Mix.Error, ~r/Invalid --name/, fn ->
      Mix.Tasks.Dala.Connect.run(["--name", "badname", "--no-iex"])
    end
  end

  test "run/1 emits JSON and exits non-zero when no nodes connect" do
    Application.put_env(:dala_dev, :connect_task_hooks, %{
      app_config: fn -> :ok end,
      connect_all_report: fn opts ->
        assert opts.device == "MISSING"
        assert opts.timeout_ms == 10_000

        DalaDev.Connect.Report.new([
          DalaDev.Connect.Result.new(
            nil,
            :error,
            :discovery,
            DalaDev.Diagnostic.error("connect.target.not_found", "No device matched \"MISSING\"",
              detail: "Available targets: S1",
              remediation: ["Run `mix dala.devices` to list available device IDs."],
              data: %{device_id: "MISSING", available: ["S1"]}
            ), target: "MISSING", platform: :unknown)
        ])
      end
    })

    io =
      capture_io(:stdio, fn ->
        assert_raise Mix.Error, ~r/No nodes connected/, fn ->
          Mix.Tasks.Dala.Connect.run([
            "--json",
            "--device",
            "MISSING",
            "--timeout",
            "10",
            "--name",
            "dev@127.0.0.1"
          ])
        end
      end)

    decoded = Jason.decode!(String.trim(io))
    assert decoded["ok"] == false
    assert decoded["exit_code"] == 1
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "connect.target.not_found"))
  end
end
