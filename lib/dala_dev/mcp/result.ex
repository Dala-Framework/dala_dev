defmodule DalaDev.MCP.Result do
  @moduledoc """
  Normalizes tool results and errors into MCP-friendly structured payloads.
  """

  alias DalaDev.Diagnostic

  @spec ok(term()) :: map()
  def ok(data \\ %{}) do
    %{"ok" => true, "status" => "ok", "data" => normalize(data)}
  end

  @spec job(map()) :: map()
  def job(data) when is_map(data) do
    %{"ok" => true, "status" => "accepted", "job" => normalize(data)}
  end

  @spec error(term(), keyword()) :: map()
  def error(message, opts \\ [])

  def error(%Diagnostic{} = diagnostic, opts) do
    message = Keyword.get(opts, :message, diagnostic.summary)

    %{
      "ok" => false,
      "status" => "error",
      "error" => %{
        "message" => message,
        "id" => diagnostic.id,
        "severity" => Atom.to_string(diagnostic.severity),
        "detail" => diagnostic.detail,
        "remediation" => diagnostic.remediation || [],
        "log_path" => diagnostic.log_path,
        "data" => normalize(diagnostic.data || %{})
      }
    }
  end

  def error(message, opts) when is_binary(message) do
    %{
      "ok" => false,
      "status" => "error",
      "error" => %{
        "message" => message,
        "id" => Keyword.get(opts, :id, "mcp.error"),
        "detail" => Keyword.get(opts, :detail),
        "remediation" => Keyword.get(opts, :remediation, []),
        "data" => normalize(Keyword.get(opts, :data, %{}))
      }
    }
  end

  def error({:error, reason}, opts), do: error(format_reason(reason), opts)
  def error(reason, opts), do: error(format_reason(reason), opts)

  @spec format_reason(term()) :: String.t()
  def format_reason(reason) when is_binary(reason), do: reason
  def format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  def format_reason(%Diagnostic{} = d), do: d.summary
  def format_reason(reason), do: inspect(reason)

  @spec normalize(term()) :: term()
  def normalize(%Diagnostic{} = d), do: Diagnostic.to_map(d)
  def normalize(%_{} = struct), do: struct |> Map.from_struct() |> normalize()

  def normalize(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {normalize_key(k), normalize(v)} end)
  end

  def normalize(list) when is_list(list), do: Enum.map(list, &normalize/1)
  def normalize(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> normalize()

  def normalize(atom) when is_atom(atom) and atom not in [true, false, nil],
    do: Atom.to_string(atom)

  def normalize(other), do: other

  defp normalize_key(k) when is_binary(k), do: k
  defp normalize_key(k) when is_atom(k), do: Atom.to_string(k)
  defp normalize_key(k), do: to_string(k)
end
