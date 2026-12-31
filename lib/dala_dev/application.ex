defmodule DalaDev.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      DalaDev.Remote,
      DalaDev.MCP.Jobs
    ]

    opts = [strategy: :one_for_one, name: DalaDev.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
