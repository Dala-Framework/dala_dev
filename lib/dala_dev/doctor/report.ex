defmodule DalaDev.Doctor.Report do
  @moduledoc """
  Structured result of a grouped doctor check run.

  A report contains ordered sections, each holding a list of
  `DalaDev.Diagnostic` structs, plus a flat list of all diagnostics. It can be
  rendered as JSON via `to_map/1` without printing anything.
  """

  alias DalaDev.{Diagnostic, Diagnostics}

  @type section :: %{name: String.t(), diagnostics: [Diagnostic.t()]}

  @type t :: %__MODULE__{
          sections: [section()],
          diagnostics: [Diagnostic.t()]
        }

  defstruct sections: [], diagnostics: []

  @spec new([section()]) :: t()
  def new(sections) when is_list(sections) do
    diagnostics = Enum.flat_map(sections, fn %{diagnostics: items} -> items end)
    %__MODULE__{sections: sections, diagnostics: diagnostics}
  end

  @doc "Returns severity counts across all diagnostics in the report."
  @spec counts(t()) :: %{ok: non_neg_integer(), warn: non_neg_integer(), error: non_neg_integer()}
  def counts(%__MODULE__{diagnostics: diagnostics}), do: Diagnostics.counts(diagnostics)

  @doc "Returns true when any error-severity diagnostic is present."
  @spec any_error?(t()) :: boolean()
  def any_error?(%__MODULE__{diagnostics: diagnostics}), do: Diagnostics.any_error?(diagnostics)

  @doc "Returns true when errors are absent and at least one warning is present."
  @spec warning_only?(t()) :: boolean()
  def warning_only?(%__MODULE__{diagnostics: diagnostics}),
    do: Diagnostics.warning_only?(diagnostics)

  @doc "Returns a JSON-ready map with string keys."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = report) do
    summary = counts(report)
    ok? = summary.error == 0

    %{
      "ok" => ok?,
      "exit_code" => if(ok?, do: 0, else: 1),
      "summary" => %{
        "ok" => summary.ok,
        "warn" => summary.warn,
        "error" => summary.error
      },
      "sections" => Enum.map(report.sections, &section_to_map/1),
      "diagnostics" => Diagnostics.to_map(report.diagnostics)
    }
  end

  @doc "Encodes the report as a JSON string."
  @spec to_json(t()) :: String.t()
  def to_json(%__MODULE__{} = report), do: report |> to_map() |> Jason.encode!()

  defp section_to_map(%{name: name, diagnostics: diagnostics}) do
    %{
      "name" => name,
      "diagnostics" => Diagnostics.to_map(diagnostics)
    }
  end
end
