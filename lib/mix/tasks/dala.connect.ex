defmodule Mix.Tasks.Dala.Connect do
  use Mix.Task

  @shortdoc "Connect IEx to all running dala devices"

  @moduledoc """
  Discovers connected Android and iOS devices, sets up USB tunnels,
  restarts the app on each device, waits for Erlang nodes to come online,
  then drops into an IEx session connected to all of them.

      mix dala.connect

  ## Options

    * `--device <id>`  — target a specific device (from `mix dala.devices`)
    * `--timeout <s>`  — seconds to wait for each node (default: 25)
    * `--no-iex`       — set up connections but don't start IEx (print node names instead)
    * `--name`         — local node name for this session (default: `dala_dev@127.0.0.1`)
    * `--cookie`       — Erlang cookie (default: `dala_secret`)
    * `--json`         — emit a single JSON document to stdout
    * `--quiet`        — suppress non-error output
    * `--verbose`      — include command/evidence details

  ## Multiple simultaneous sessions

  Because Erlang distribution allows many nodes to connect to the same device,
  you can run multiple independent sessions at the same time. Use `--name` to
  give each one a unique identity:

      # Terminal 1 — interactive developer session
      mix dala.connect --name dala_dev_1@127.0.0.1

      # Terminal 2 — agent or second developer
      mix dala.connect --name dala_dev_2@127.0.0.1

  Both see the same live device state and can call `Dala.Test.*` and `nl/1`
  independently without interfering with each other.
  """

  @switches [
    iex: :boolean,
    cookie: :string,
    name: :string,
    device: :string,
    timeout: :integer,
    json: :boolean,
    quiet: :boolean,
    verbose: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, _, invalid} =
        DalaDev.CLI.parse(args, switches: @switches, aliases: [c: :cookie, n: :name, d: :device])

      DalaDev.CLI.configure_output(opts)

      if invalid != [] do
        Mix.raise("Invalid option(s): #{Enum.map_join(invalid, ", ", fn {k, _} -> k end)}")
      end

      no_iex = Keyword.get(opts, :iex, true) == false
      cookie = opts |> Keyword.get(:cookie, "dala_secret") |> String.to_atom()
      local_name = validate_name!(Keyword.get(opts, :name, "dala_dev@127.0.0.1"))
      device = opts[:device]
      timeout_ms = validate_timeout!(Keyword.get(opts, :timeout, 25))

      hooks = Application.get_env(:dala_dev, :connect_task_hooks, %{})
      app_config = Map.get(hooks, :app_config, fn -> Mix.Task.run("app.config") end)
      app_config.()

      connect_all = Map.get(hooks, :connect_all, &DalaDev.Connector.connect_all/1)

      report =
        cond do
          is_function(Map.get(hooks, :connect_all_report), 1) ->
            hooks.connect_all_report.(%{
              cookie: cookie,
              device: device,
              timeout_ms: timeout_ms,
              name: local_name
            })

          Map.has_key?(hooks, :connect_all) ->
            {connected, failed} = connect_all.(cookie: cookie)
            wrap_legacy(connected, failed)

          true ->
            DalaDev.Connector.connect_all_report(
              cookie: cookie,
              device: device,
              timeout_ms: timeout_ms,
              name: local_name
            )
        end

      emit_report(report, opts)

      cond do
        report.connected == [] ->
          Mix.raise("No nodes connected")

        opts[:json] == true or no_iex ->
          :ok

        true ->
          start_iex(Enum.map(report.connected, & &1.device), cookie, local_name, hooks)
      end
    end
  end

  defp wrap_legacy(connected, failed) do
    results =
      Enum.map(connected, fn d ->
        DalaDev.Connect.Result.new(
          d,
          :ok,
          :wait,
          DalaDev.Diagnostic.ok("connect.target.ok", "Connected",
            data: %{target: map_get(d, :serial), node: map_get(d, :node)}
          )
        )
      end) ++
        Enum.map(failed, fn d ->
          DalaDev.Connect.Result.new(
            d,
            :error,
            :wait,
            DalaDev.Diagnostic.error(
              "connect.target.failed",
              map_get(d, :error) || "Connection failed",
              data: %{target: map_get(d, :serial), node: map_get(d, :node)}
            )
          )
        end)

    DalaDev.Connect.Report.new(results, preflight: [])
  end

  defp map_get(nil, _), do: nil
  defp map_get(map, key) when is_map(map), do: Map.get(map, key)
  defp map_get(_, _), do: nil

  defp emit_report(report, opts) do
    if opts[:json] do
      DalaDev.Output.json(DalaDev.Connect.Report.to_map(report))
    else
      if report.connected != [] and opts[:iex] == false do
        DalaDev.Output.info("Nodes ready:")
        Enum.each(report.connected, fn r -> DalaDev.Output.info("  #{r.node || r.target}") end)
      end

      if report.connected == [] do
        DalaDev.Output.warn("No nodes connected. Nothing to do.")
        DalaDev.Output.hint("Try: mix dala.devices   to diagnose connection issues")
      end
    end
  end

  defp validate_timeout!(seconds) when is_integer(seconds) and seconds > 0, do: seconds * 1000

  defp validate_timeout!(seconds),
    do: Mix.raise("Invalid --timeout #{inspect(seconds)} (expected positive integer seconds)")

  defp validate_name!(name) when is_binary(name) do
    # Accept node@host shape (no spaces, exactly one @ separator with content on both sides).
    parts = String.split(name, "@")

    valid? =
      length(parts) == 2 and
        Enum.all?(parts, fn p -> p != "" and not String.contains?(p, " ") end)

    if valid? do
      String.to_atom(name)
    else
      Mix.raise("Invalid --name #{inspect(name)} (expected node@host)")
    end
  end

  defp validate_name!(name) when is_atom(name), do: name
  defp validate_name!(name), do: Mix.raise("Invalid --name #{inspect(name)}")

  # ... keep existing start_iex/default_iex_start/iex_started? below

  defp start_iex(connected, cookie, local_name, hooks) do
    DalaDev.Output.step("Starting IEx (connected to #{length(connected)} device(s))")

    DalaDev.Output.info("Node.list()       — see connected nodes")
    DalaDev.Output.info("nl(MyModule)      — hot-push code to all nodes")
    DalaDev.Output.info("")

    # Start distribution on the local node and connect to all devices.
    unless Node.alive?() do
      node_start = Map.get(hooks, :node_start, &Node.start/2)
      node_start.(local_name, :longnames)
      if Node.alive?(), do: Node.set_cookie(cookie)
    end

    Enum.each(connected, fn d ->
      if Node.alive?(), do: Node.set_cookie(d.node, cookie)
      Node.connect(d.node)
    end)

    # Hand off to IEx in this process — tunnels stay alive via adb daemon.
    iex_start =
      Map.get(hooks, :iex_start, fn ->
        default_iex_start(started?: iex_started?(hooks))
      end)

    iex_start.()
  end

  @doc false
  def default_iex_start(opts \\ []) do
    started? = Keyword.get_lazy(opts, :started?, fn -> iex_started?(%{}) end)
    start_fun = Keyword.get(opts, :start_fun, fn -> apply(IEx, :start, []) end)

    if started? do
      :ok
    else
      try do
        start_fun.()
      rescue
        e in UndefinedFunctionError ->
          if e.module == IEx and e.function == :start and e.arity == 0 do
            DalaDev.Output.warn("IEx shell is not running.")
            DalaDev.Output.hint("Re-run with: iex -S mix dala.connect")
            :ok
          else
            reraise e, __STACKTRACE__
          end
      end
    end
  end

  defp iex_started?(hooks) do
    started_fun =
      Map.get(hooks, :iex_started?, fn ->
        Code.ensure_loaded?(IEx) and
          Keyword.has_key?(IEx.__info__(:functions), :started?) and
          apply(IEx, :started?, [])
      end)

    started_fun.()
  end
end
