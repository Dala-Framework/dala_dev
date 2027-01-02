defmodule DalaDev.Diagnostic do
  @moduledoc """
  A structured, self-describing result for checks, build steps, deploy
  targets, connect phases, and command failures.

  Every diagnostic has a stable `id`, a `severity` (`:ok`, `:warn`, or
  `:error`), a concise `summary`, and optional `detail`, `remediation`,
  `log_path`, and structured `data` fields. `to_map/1` returns a JSON-ready
  representation with string keys.
  """

  @type severity :: :ok | :warn | :error

  @type t :: %__MODULE__{
          id: String.t(),
          severity: severity(),
          summary: String.t(),
          detail: String.t() | nil,
          remediation: [String.t()] | nil,
          log_path: String.t() | nil,
          data: map()
        }

  @enforce_keys [:id, :severity, :summary]
  defstruct [
    :id,
    :severity,
    :summary,
    detail: nil,
    remediation: nil,
    log_path: nil,
    data: %{}
  ]

  @doc """
  Builds a diagnostic. `opts` may be a keyword list or map with `:detail`,
  `:remediation`, `:log_path`, and `:data`.
  """
  @spec new(String.t(), severity(), String.t(), keyword() | map()) :: t()
  def new(id, severity, summary, opts \\ [])
      when is_binary(id) and severity in [:ok, :warn, :error] and is_binary(summary) do
    opts = Map.new(opts)

    %__MODULE__{
      id: id,
      severity: severity,
      summary: summary,
      detail: normalize_detail(opts[:detail]),
      remediation: normalize_remediation(opts[:remediation]),
      log_path: opts[:log_path],
      data: normalize_data(opts[:data])
    }
  end

  @spec ok(String.t(), String.t(), keyword() | map()) :: t()
  def ok(id, summary, opts \\ []), do: new(id, :ok, summary, strip_remediation(opts))

  @spec warn(String.t(), String.t(), keyword() | map()) :: t()
  def warn(id, summary, opts \\ []), do: new(id, :warn, summary, opts)

  @spec error(String.t(), String.t(), keyword() | map()) :: t()
  def error(id, summary, opts \\ []), do: new(id, :error, summary, opts)

  @doc "Returns true when the diagnostic has error severity."
  @spec error?(t()) :: boolean()
  def error?(%__MODULE__{severity: :error}), do: true
  def error?(%__MODULE__{}), do: false

  @doc "Returns a JSON-ready map with string keys."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = d) do
    %{
      "id" => d.id,
      "severity" => Atom.to_string(d.severity),
      "summary" => d.summary,
      "detail" => d.detail,
      "remediation" => d.remediation || [],
      "log_path" => d.log_path,
      "data" => json_data(d.data || %{})
    }
  end

  defp normalize_detail(nil), do: nil
  defp normalize_detail(detail) when is_binary(detail), do: detail
  defp normalize_detail(detail), do: inspect(detail)

  defp normalize_remediation(nil), do: nil
  defp normalize_remediation(text) when is_binary(text), do: [text]

  defp normalize_remediation(list) when is_list(list) do
    Enum.map(list, fn
      item when is_binary(item) -> item
      item -> to_string(item)
    end)
  end

  defp normalize_data(nil), do: %{}
  defp normalize_data(data) when is_map(data), do: data
  defp normalize_data(data) when is_list(data), do: Map.new(data)

  # Successful diagnostics never carry remediation noise (spec requirement).
  defp strip_remediation(opts) do
    opts
    |> Map.new()
    |> Map.put(:remediation, nil)
    |> Map.to_list()
  end

  # JSON encoding turns atom values into strings and tuple keys would break;
  # normalize recursively so callers can assert on plain string-keyed maps.
  defp json_data(value) when is_map(value) do
    Map.new(value, fn {k, v} -> {json_key(k), json_data(v)} end)
  end

  defp json_data(value) when is_list(value), do: Enum.map(value, &json_data/1)

  defp json_data(value) when is_atom(value) and value not in [true, false, nil],
    do: Atom.to_string(value)

  defp json_data(value), do: value

  defp json_key(key) when is_binary(key), do: key
  defp json_key(key) when is_atom(key), do: Atom.to_string(key)
  defp json_key(key), do: to_string(key)
end
