defmodule Mix.Tasks.Dala.Mcp do
  use Mix.Task

  @shortdoc "Start MCP server for AI agents (stdio)"

  @moduledoc """
  Starts a Model Context Protocol (MCP) server exposing DalaDev tools.

  ## Usage

      mix dala.mcp

  This runs an MCP stdio server (JSON-RPC over stdin/stdout) intended to be
  launched by an MCP-capable agent/client in a Dala app project.

  ## Options

    * `--quiet` - suppress non-MCP output (default behavior for stdio)

  ## Example MCP client config

      {
        "mcpServers": {
          "dala": {
            "command": "mix",
            "args": ["dala.mcp"],
            "cwd": "/path/to/dala_app"
          }
        }
      }

  For HTTP/SSE, run `mix dala.server` or `mix dala.web` and use the `/mcp` endpoint.
  """

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, _, _} = DalaDev.CLI.parse(args, switches: [quiet: :boolean])
      _ = opts

      Mix.Task.run("app.start")
      DalaDev.Output.configure(quiet: true, json: false)
      DalaDev.MCP.Server.start()
    end
  end
end
