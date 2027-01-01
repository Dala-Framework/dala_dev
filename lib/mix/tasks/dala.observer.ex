defmodule Mix.Tasks.Dala.Observer do
  @moduledoc """
  Start the Dala Observer web interface for remote node monitoring.

  Similar to `:observer.start()` but runs as a web interface and supports
  monitoring remote nodes via RPC.
  """

  use Mix.Task

  @default_port 4000

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      DalaDev.CLI.configure_output([])
      hooks = Application.get_env(:dala_dev, :observer_task_hooks, %{})

      {opts, _, _} =
        DalaDev.CLI.parse(args,
          switches: [port: :integer, node: :string, name: :string, cookie: :string],
          aliases: [p: :port, n: :node]
        )

      port = Keyword.get(opts, :port, @default_port)
      target_node = Keyword.get(opts, :node, nil)
      node_name = Keyword.get(opts, :name, nil)
      cookie = Keyword.get(opts, :cookie, :erlang.get_cookie())

      if node_name do
        node_start = Map.get(hooks, :node_start, &Node.start/2)
        {:ok, _} = node_start.(:"#{node_name}", :shortnames)
      end

      if cookie && Node.alive?() do
        set_cookie = Map.get(hooks, :set_cookie, &Node.set_cookie/1)
        set_cookie.(cookie |> to_string() |> String.to_atom())
      end

      if target_node do
        target = target_node |> to_string() |> String.to_atom()
        node_connect = Map.get(hooks, :node_connect, &Node.connect/1)

        case node_connect.(target) do
          true -> DalaDev.Output.success("Connected to #{target}")
          false -> DalaDev.Output.error("Failed to connect to #{target}")
        end
      end

      DalaDev.Output.info("Starting Dala Observer on http://localhost:#{port}/observer")

      if target_node do
        DalaDev.Output.info("Initially observing: #{target_node}")
      end

      Application.put_env(:dala_dev, DalaDev.Server.Endpoint,
        http: [port: port],
        server: true,
        secret_key_base: "observe_key_base_#{:crypto.strong_rand_bytes(16) |> Base.encode64()}"
      )

      ensure_started = Map.get(hooks, :ensure_started, &Application.ensure_all_started/1)
      {:ok, _} = ensure_started.(:phoenix)
      {:ok, _} = ensure_started.(:phoenix_live_view)
      {:ok, _} = ensure_started.(:bandit)

      start_endpoint =
        Map.get(hooks, :start_endpoint, fn -> apply(DalaDev.Server.Endpoint, :start_link, []) end)

      start_endpoint.()

      sleep = Map.get(hooks, :sleep, fn -> :timer.sleep(:infinity) end)
      sleep.()
    end
  end
end
