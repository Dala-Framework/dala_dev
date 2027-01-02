defmodule DalaDev.Deploy.Report do
  @moduledoc false

  alias DalaDev.Deploy.Result
  alias DalaDev.Diagnostics

  defstruct results: [],
            deployed: [],
            failed: [],
            skipped: [],
            diagnostics: [],
            preflight: [],
            preflight_overridden: false,
            build: nil,
            ok: true,
            status: :ok

  @type t :: %__MODULE__{}

  @spec new([Result.t()], keyword()) :: t()
  def new(results, opts \\ []) do
    preflight = Keyword.get(opts, :preflight, [])
    build = Keyword.get(opts, :build)
    diagnostics = Keyword.get(opts, :diagnostics, [])
    preflight_overridden = Keyword.get(opts, :preflight_overridden, false)

    all_diags =
      diagnostics ++
        preflight ++ Enum.flat_map(results, & &1.diagnostics) ++ build_diagnostics(build)

    failed? = Enum.any?(results, &(&1.status == :error)) or Diagnostics.any_error?(all_diags)

    %__MODULE__{
      results: results,
      deployed: Enum.filter(results, &(&1.status == :ok)),
      failed: Enum.filter(results, &(&1.status == :error)),
      skipped: Enum.filter(results, &(&1.status == :skipped)),
      diagnostics: all_diags,
      preflight: preflight,
      preflight_overridden: preflight_overridden,
      build: build,
      ok: not failed?,
      status: if(failed?, do: :error, else: :ok)
    }
  end

  defp build_diagnostics(nil), do: []
  defp build_diagnostics(%{diagnostics: diags}) when is_list(diags), do: diags
  defp build_diagnostics(_), do: []

  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = r) do
    %{
      "ok" => r.ok,
      "status" => Atom.to_string(r.status),
      "exit_code" => if(r.ok, do: 0, else: 1),
      "preflight_overridden" => r.preflight_overridden,
      "preflight" => Diagnostics.to_map(r.preflight),
      "build" => build_to_map(r.build),
      "deploy" => %{
        "deployed" => Enum.map(r.deployed, &Result.to_map/1),
        "failed" => Enum.map(r.failed, &Result.to_map/1),
        "skipped" => Enum.map(r.skipped, &Result.to_map/1)
      },
      "diagnostics" => Diagnostics.to_map(r.diagnostics)
    }
  end

  defp build_to_map(nil), do: nil
  defp build_to_map(%{__struct__: _} = build), do: build.__struct__.to_map(build)
  defp build_to_map(map) when is_map(map), do: map
end
