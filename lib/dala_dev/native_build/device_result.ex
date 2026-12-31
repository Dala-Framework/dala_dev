defmodule DalaDev.NativeBuild.DeviceResult do
  @moduledoc """
  Per-device outcome of an Android APK install attempt.
  """

  alias DalaDev.Diagnostic

  @enforce_keys [:serial, :status, :diagnostic]
  defstruct [:serial, :status, :stage, :diagnostic, :log_path]

  @type status :: :ok | :error | :skipped
  @type t :: %__MODULE__{
          serial: String.t(),
          status: status(),
          stage: atom() | nil,
          diagnostic: Diagnostic.t(),
          log_path: String.t() | nil
        }

  @spec new(String.t(), status(), Diagnostic.t(), keyword()) :: t()
  def new(serial, status, diagnostic, opts \\ []) do
    %__MODULE__{
      serial: serial,
      status: status,
      stage: Keyword.get(opts, :stage, :install),
      diagnostic: diagnostic,
      log_path: Keyword.get(opts, :log_path) || diagnostic.log_path
    }
  end

  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = result) do
    %{
      "serial" => result.serial,
      "status" => Atom.to_string(result.status),
      "stage" => result.stage && Atom.to_string(result.stage),
      "diagnostic" => Diagnostic.to_map(result.diagnostic),
      "log_path" => result.log_path
    }
  end
end
