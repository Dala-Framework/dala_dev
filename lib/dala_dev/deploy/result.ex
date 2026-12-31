defmodule DalaDev.Deploy.Result do
  @moduledoc false

  alias DalaDev.Diagnostic

  @enforce_keys [:platform, :target, :status, :stage, :diagnostic]
  defstruct [
    :platform,
    :target,
    :name,
    :node,
    :device,
    :status,
    :stage,
    :method,
    :diagnostic,
    diagnostics: []
  ]

  @type t :: %__MODULE__{}

  @spec new(map() | nil, atom(), atom(), atom(), Diagnostic.t(), keyword()) :: t()
  def new(device, status, stage, platform, diagnostic, opts \\ []) do
    %__MODULE__{
      device: device,
      platform: platform || (device && device.platform),
      target: (device && (device.serial || device.name)) || Keyword.get(opts, :target),
      name: (device && (device.name || device.serial)) || Keyword.get(opts, :name),
      node: device && device.node,
      status: status,
      stage: stage,
      method: Keyword.get(opts, :method),
      diagnostic: diagnostic,
      diagnostics: Keyword.get(opts, :diagnostics, [diagnostic])
    }
  end

  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = r) do
    %{
      "platform" => r.platform && Atom.to_string(r.platform),
      "target" => r.target,
      "name" => r.name,
      "node" => if(r.node, do: to_string(r.node)),
      "status" => Atom.to_string(r.status),
      "stage" => r.stage && Atom.to_string(r.stage),
      "method" => r.method && Atom.to_string(r.method),
      "diagnostic" => Diagnostic.to_map(r.diagnostic),
      "diagnostics" => Enum.map(r.diagnostics, &Diagnostic.to_map/1)
    }
  end
end
