defmodule DalaDev.MCP.Tool do
  @moduledoc """
  Describes an MCP tool exposed by DalaDev.
  """

  @type mode :: :sync | :job
  @type safety :: :normal | :confirm

  @type t :: %__MODULE__{
          name: String.t(),
          description: String.t(),
          input_schema: map(),
          handler: (map() -> {:ok, term()} | {:error, term()}),
          mode: mode(),
          safety: safety(),
          command: String.t() | nil,
          group: atom()
        }

  @enforce_keys [:name, :description, :input_schema, :handler]
  defstruct [
    :name,
    :description,
    :input_schema,
    :handler,
    :command,
    mode: :sync,
    safety: :normal,
    group: :general
  ]

  @spec to_mcp(t()) :: map()
  def to_mcp(%__MODULE__{} = tool) do
    %{
      "name" => tool.name,
      "description" => tool.description,
      "inputSchema" => tool.input_schema
    }
  end
end
