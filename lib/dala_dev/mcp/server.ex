defmodule DalaDev.MCP.Server do
  @moduledoc """
  Stdio MCP server loop.
  """

  alias DalaDev.MCP.Protocol

  @spec start(keyword()) :: :ok
  def start(_opts \\ []) do
    DalaDev.MCP.Jobs.ensure_started()
    loop()
  end

  defp loop do
    case IO.read(:stdio, :line) do
      :eof ->
        :ok

      {:error, _reason} ->
        :ok

      line when is_binary(line) ->
        line = String.trim(line)

        unless line == "" do
          case Protocol.handle_json(line) do
            nil -> :ok
            response -> IO.write(:stdio, response <> "\n")
          end
        end

        loop()
    end
  end
end
