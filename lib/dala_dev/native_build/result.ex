defmodule DalaDev.NativeBuild.Result do
  @moduledoc """
  Structured outcome of one native build target (for example an Android debug
  APK or an iOS simulator build).

  `stage` is the failing stage when `status` is `:error`, `:config` for a
  skipped platform, and `:complete` on success.
  """

  alias DalaDev.{Diagnostic, Diagnostics}
  alias DalaDev.NativeBuild.DeviceResult

  @enforce_keys [:platform, :target, :status, :stage, :diagnostic]
  defstruct [
    :platform,
    :target,
    :status,
    :stage,
    :diagnostic,
    :log_path,
    diagnostics: [],
    devices: []
  ]

  @type status :: :ok | :error | :skipped
  @type t :: %__MODULE__{
          platform: :android | :ios,
          target: atom(),
          status: status(),
          stage: atom(),
          diagnostic: Diagnostic.t(),
          log_path: String.t() | nil,
          diagnostics: [Diagnostic.t()],
          devices: [DeviceResult.t()]
        }

  @spec new(:android | :ios, atom(), status(), atom(), Diagnostic.t(), keyword()) :: t()
  def new(platform, target, status, stage, diagnostic, opts \\ []) do
    extras = List.wrap(Keyword.get(opts, :diagnostics, []))

    %__MODULE__{
      platform: platform,
      target: target,
      status: status,
      stage: stage,
      diagnostic: diagnostic,
      log_path: Keyword.get(opts, :log_path) || diagnostic.log_path,
      diagnostics: [diagnostic | extras],
      devices: Keyword.get(opts, :devices, [])
    }
  end

  @spec ok?(t()) :: boolean()
  def ok?(%__MODULE__{status: :ok}), do: true
  def ok?(_), do: false

  @spec error?(t()) :: boolean()
  def error?(%__MODULE__{status: :error}), do: true
  def error?(_), do: false

  @spec skipped?(t()) :: boolean()
  def skipped?(%__MODULE__{status: :skipped}), do: true
  def skipped?(_), do: false

  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = result) do
    %{
      "platform" => Atom.to_string(result.platform),
      "target" => Atom.to_string(result.target),
      "status" => Atom.to_string(result.status),
      "stage" => Atom.to_string(result.stage),
      "diagnostic" => Diagnostic.to_map(result.diagnostic),
      "diagnostics" => Diagnostics.to_map(result.diagnostics),
      "log_path" => result.log_path,
      "devices" => Enum.map(result.devices, &DeviceResult.to_map/1)
    }
  end
end
