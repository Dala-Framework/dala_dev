defmodule DalaDev.MCP.Registry do
  @moduledoc """
  Registry lookup for MCP tools.
  """

  alias DalaDev.MCP.{Catalog, Tool}

  @spec list() :: [Tool.t()]
  def list, do: Catalog.tools()

  @spec fetch(String.t()) :: Tool.t() | nil
  def fetch(name) when is_binary(name) do
    Enum.find(list(), fn tool -> tool.name == name end)
  end

  @spec command_names() :: [String.t()]
  def command_names do
    list()
    |> Enum.filter(&(&1.group == :command))
    |> Enum.map(& &1.command)
    |> Enum.uniq()
  end
end
