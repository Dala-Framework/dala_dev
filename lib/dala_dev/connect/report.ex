defmodule DalaDev.Connect.Report do
  @moduledoc false
  alias DalaDev.Connect.Result
  alias DalaDev.Diagnostics

  defstruct results: [],
            connected: [],
            failed: [],
            skipped: [],
            diagnostics: [],
            preflight: [],
            ok: true,
            status: :ok

  def new(results, opts \\ []) do
    preflight = Keyword.get(opts, :preflight, [])

    diagnostics =
      Keyword.get(opts, :diagnostics, []) ++ preflight ++ Enum.flat_map(results, & &1.diagnostics)

    connected = Enum.filter(results, &(&1.status == :ok))
    failed = Enum.filter(results, &(&1.status == :error))
    skipped = Enum.filter(results, &(&1.status == :skipped))

    # Spec: zero when at least one device node is connected, non-zero when no devices found or no node connects.
    ok = connected != []

    %__MODULE__{
      results: results,
      connected: connected,
      failed: failed,
      skipped: skipped,
      diagnostics: diagnostics,
      preflight: preflight,
      ok: ok,
      status: if(ok, do: :ok, else: :error)
    }
  end

  def to_map(%__MODULE__{} = r) do
    %{
      "ok" => r.ok,
      "status" => Atom.to_string(r.status),
      "exit_code" => if(r.ok, do: 0, else: 1),
      "preflight" => Diagnostics.to_map(r.preflight),
      "connected" => Enum.map(r.connected, &Result.to_map/1),
      "failed" => Enum.map(r.failed, &Result.to_map/1),
      "skipped" => Enum.map(r.skipped, &Result.to_map/1),
      "diagnostics" => Diagnostics.to_map(r.diagnostics)
    }
  end
end
