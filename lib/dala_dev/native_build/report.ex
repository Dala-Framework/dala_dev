defmodule DalaDev.NativeBuild.Report do
  @moduledoc """
  Aggregate native build report with per-target results and diagnostics.

  The report is JSON-serializable through `to_map/1` (or `json/1`) for
  consumption by deploy and release callers.
  """

  alias DalaDev.{Diagnostic, Diagnostics}
  alias DalaDev.NativeBuild.Result

  @enforce_keys [:results]
  defstruct [:status, :ok, results: [], diagnostics: [], notices: []]

  @type t :: %__MODULE__{
          status: :ok | :error,
          ok: boolean(),
          results: [Result.t()],
          diagnostics: [Diagnostic.t()],
          notices: [Diagnostic.t()]
        }

  @spec new([Result.t()], keyword()) :: t()
  def new(results, opts \\ []) when is_list(results) do
    notices = Keyword.get(opts, :notices, [])
    diagnostics = Enum.flat_map(results, & &1.diagnostics) ++ notices
    failed? = Enum.any?(results, &(&1.status == :error)) or Diagnostics.any_error?(notices)

    %__MODULE__{
      results: results,
      notices: notices,
      diagnostics: diagnostics,
      ok: not failed?,
      status: if(failed?, do: :error, else: :ok)
    }
  end

  @spec ok?(t()) :: boolean()
  def ok?(%__MODULE__{ok: ok}), do: ok

  @spec error?(t()) :: boolean()
  def error?(%__MODULE__{status: :error}), do: true
  def error?(_), do: false

  @doc "Returns a JSON-ready map with string keys."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = report) do
    %{
      "ok" => report.ok,
      "status" => Atom.to_string(report.status),
      "exit_code" => if(report.ok, do: 0, else: 1),
      "results" => Enum.map(report.results, &Result.to_map/1),
      "diagnostics" => Diagnostics.to_map(report.diagnostics)
    }
  end

  @doc "Encodes the report as JSON."
  @spec json(t()) :: String.t()
  def json(%__MODULE__{} = report), do: report |> to_map() |> Jason.encode!()
end
