defmodule DalaDev.Connect.Result do
  @moduledoc false
  alias DalaDev.Diagnostic

  @enforce_keys [:platform, :target, :status, :phase, :diagnostic]
  defstruct [
    :platform,
    :target,
    :name,
    :node,
    :device,
    :status,
    :phase,
    :diagnostic,
    diagnostics: []
  ]

  @type t :: %__MODULE__{}

  def new(device, status, phase, diagnostic, opts \\ []) do
    %__MODULE__{
      device: device,
      platform: getf(device, :platform) || Keyword.get(opts, :platform),
      target: getf(device, :serial) || getf(device, :name) || Keyword.get(opts, :target),
      name: getf(device, :name) || getf(device, :serial) || Keyword.get(opts, :name),
      node: getf(device, :node) || Keyword.get(opts, :node),
      status: status,
      phase: phase,
      diagnostic: diagnostic,
      diagnostics: Keyword.get(opts, :diagnostics, [diagnostic])
    }
  end

  defp getf(nil, _key), do: nil
  defp getf(map, key) when is_map(map), do: Map.get(map, key)
  defp getf(_, _), do: nil

  def to_map(%__MODULE__{} = r) do
    %{
      "platform" => r.platform && Atom.to_string(r.platform),
      "target" => r.target,
      "name" => r.name,
      "node" => if(r.node, do: to_string(r.node)),
      "status" => Atom.to_string(r.status),
      "phase" => r.phase && Atom.to_string(r.phase),
      "diagnostic" => Diagnostic.to_map(r.diagnostic),
      "diagnostics" => Enum.map(r.diagnostics, &Diagnostic.to_map/1)
    }
  end
end
