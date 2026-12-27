defmodule DalaDev.Build.Targets do
  @moduledoc false

  @ios_udid_long DalaDev.Utils.compile_regex("^[0-9A-Fa-f]{40}$")
  @ios_udid_short DalaDev.Utils.compile_regex("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}$")

  @spec detect_physical_ios() :: String.t() | nil
  def detect_physical_ios do
    auto_detect_physical_ios()
  end

  defp auto_detect_physical_ios do
    if System.find_executable("xcrun") do
      physical =
        DalaDev.Discovery.IOS.list_devices()
        |> Enum.filter(&(&1.type == :physical and &1.status in [:connected, :discovered]))

      case physical do
        [device] ->
          DalaDev.Output.info("  Auto-detected physical device: #{device.name || device.serial}")
          device.serial

        [_ | _] ->
          DalaDev.Output.warn(
            "  Multiple physical devices connected — use --device <id> to pick one. Building for simulator."
          )

          nil

        [] ->
          nil
      end
    end
  end

  @spec narrow_platforms_for_device([atom()], String.t() | nil) :: [atom()]
  def narrow_platforms_for_device(platforms, nil), do: platforms

  def narrow_platforms_for_device(platforms, device_id) when is_binary(device_id) do
    narrow_platforms_for_device(platforms, device_id, &DalaDev.Discovery.IOS.list_devices/0)
  end

  @spec narrow_platforms_for_device([atom()], String.t() | nil, (-> [DalaDev.Device.t()])) :: [
          atom()
        ]
  def narrow_platforms_for_device(platforms, nil, _lister), do: platforms

  def narrow_platforms_for_device(platforms, device_id, lister)
      when is_binary(device_id) and is_function(lister, 0) do
    devices = lister.()

    if ios_device?(device_id, devices) do
      platforms -- [:android]
    else
      platforms -- [:ios]
    end
  end

  @spec ios_build_targets(%{
          toolchain: boolean(),
          sim_script: boolean(),
          physical_udid: String.t() | nil,
          all_devices: boolean()
        }) :: [:physical | :sim]
  def ios_build_targets(%{
        toolchain: toolchain,
        sim_script: sim_script,
        physical_udid: physical_udid,
        all_devices: all_devices
      }) do
    cond do
      not toolchain ->
        []

      is_binary(physical_udid) and all_devices ->
        if sim_script, do: [:physical, :sim], else: [:physical]

      is_binary(physical_udid) ->
        [:physical]

      sim_script ->
        [:sim]

      true ->
        []
    end
  end

  @spec filter_serials([String.t()], String.t() | nil) :: [String.t()]
  def filter_serials(serials, nil), do: serials

  def filter_serials(serials, id) when is_binary(id) do
    matches =
      Enum.filter(serials, fn s ->
        s == id or s == "#{id}:5555" or strip_port(s) == id
      end)

    if matches == [] do
      DalaDev.Output.warn("  ⚠  --device #{id} matched no connected adb device — skipping")
    end

    matches
  end

  @spec android_toolchain_available?(String.t()) :: boolean()
  def android_toolchain_available?(project_dir \\ File.cwd!()) do
    with true <- adb_available?(),
         {:ok, sdk_dir} <- DalaDev.Build.Config.read_sdk_dir(project_dir) do
      File.dir?(sdk_dir)
    else
      _ -> false
    end
  end

  @spec ios_toolchain_available?() :: boolean()
  def ios_toolchain_available? do
    macos?() and System.find_executable("xcrun") != nil
  end

  defp ios_device?(id, devices) do
    Enum.any?(devices, fn d -> DalaDev.Device.match_id?(d, id) end) or
      ios_physical_udid?(id, devices)
  end

  @doc false
  @spec ios_physical_udid?(String.t()) :: boolean()
  def ios_physical_udid?(id), do: ios_physical_udid?(id, DalaDev.Discovery.IOS.list_devices())

  @doc false
  @spec ios_physical_udid?(String.t(), [DalaDev.Device.t()]) :: boolean()
  def ios_physical_udid?(id, devices) do
    case Enum.find(devices, &(&1.serial == id)) do
      %DalaDev.Device{type: :physical} -> true
      %DalaDev.Device{type: :simulator} -> false
      nil -> Regex.match?(@ios_udid_long, id) or Regex.match?(@ios_udid_short, id)
    end
  end

  defp strip_port(s) do
    case String.split(s, ":", parts: 2) do
      [host, _port] -> host
      _ -> s
    end
  end

  defp adb_available?, do: DalaDev.Utils.adb_available?()
  defp macos?, do: match?({:unix, :darwin}, :os.type())
end
