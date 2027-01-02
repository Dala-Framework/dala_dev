defmodule DalaDev.Build.Targets do
  @moduledoc false

  @ios_udid_long DalaDev.Utils.compile_regex("^[0-9A-Fa-f]{40}$")
  @ios_udid_short DalaDev.Utils.compile_regex("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}$")

  @native_envs ~w(android-emulator android-device ios-simulator ios-device)
  @android_abis ~w(arm64-v8a armeabi-v7a x86_64 x86)
  @ios_sim_arches ~w(arm64 x86_64 universal)

  @type native_env :: %{
          env: String.t(),
          platform: :android | :ios,
          abis: [String.t()] | nil,
          arch: String.t() | nil,
          otp_targets: [atom() | String.t()],
          gradle_env: [{String.t(), String.t()}],
          script_env: [{String.t(), String.t()}],
          device: String.t() | nil,
          reason: atom()
        }

  @spec native_envs() :: [String.t()]
  def native_envs, do: @native_envs

  @spec supported_android_abis() :: [String.t()]
  def supported_android_abis, do: @android_abis

  @spec resolve_native_env(keyword()) :: {:ok, native_env()} | {:error, String.t()}
  def resolve_native_env(opts \\ []) do
    platform = Keyword.get(opts, :platform)
    target = normalize_blank(Keyword.get(opts, :target))
    device = normalize_blank(Keyword.get(opts, :device))
    ios_sim_arch = normalize_blank(Keyword.get(opts, :ios_sim_arch))
    android_abis_override = normalize_abis_override(Keyword.get(opts, :android_abis))

    with {:ok, platform} <- normalize_platform(platform),
         :ok <- validate_target_option(target),
         :ok <- validate_target_platform(target, platform),
         :ok <- validate_ios_arch_option(ios_sim_arch),
         :ok <- validate_android_abis_override(android_abis_override),
         {:ok, ios_devices} <- ios_devices_for(opts, platform),
         {:ok, android_devices} <- android_devices_for(opts, platform),
         {:ok, env, reason} <-
           resolve_env_name(%{
             target: target,
             device: device,
             platform: platform,
             ios_devices: ios_devices,
             android_devices: android_devices
           }) do
      build_env_selection(env, reason, %{
        device: device,
        ios_sim_arch: ios_sim_arch,
        android_abis_override: android_abis_override,
        android_devices: android_devices,
        host_arch: Keyword.get(opts, :host_arch) || host_arch()
      })
    end
  end

  defp normalize_blank(nil), do: nil
  defp normalize_blank(""), do: nil
  defp normalize_blank(v) when is_binary(v), do: String.trim(v)
  defp normalize_blank(v), do: v

  defp normalize_abis_override(nil), do: nil
  defp normalize_abis_override(""), do: nil
  defp normalize_abis_override(abis) when is_list(abis), do: Enum.map(abis, &to_string/1)

  defp normalize_abis_override(abis) when is_binary(abis) do
    abis
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp normalize_platform(nil),
    do: {:error, "platform is required to resolve a native build environment"}

  defp normalize_platform(:android), do: {:ok, :android}
  defp normalize_platform(:ios), do: {:ok, :ios}

  defp normalize_platform(other),
    do: {:error, "unsupported platform #{inspect(other)} (expected :android or :ios)"}

  defp validate_target_option(nil), do: :ok
  defp validate_target_option(target) when target in @native_envs, do: :ok

  defp validate_target_option(target) do
    {:error,
     "unknown --target #{inspect(target)}. Supported targets: #{Enum.join(@native_envs, ", ")}"}
  end

  defp validate_target_platform(nil, _platform), do: :ok
  defp validate_target_platform("android-" <> _rest, :android), do: :ok
  defp validate_target_platform("ios-" <> _rest, :ios), do: :ok

  defp validate_target_platform(target, platform) do
    {:error,
     "--target #{target} conflicts with --platform #{platform}. Use an #{platform} target or omit --target."}
  end

  defp validate_ios_arch_option(nil), do: :ok
  defp validate_ios_arch_option(arch) when arch in @ios_sim_arches, do: :ok

  defp validate_ios_arch_option(arch) do
    {:error,
     "unsupported iOS simulator arch #{inspect(arch)}. Supported: #{Enum.join(@ios_sim_arches, ", ")}"}
  end

  defp validate_android_abis_override(nil), do: :ok

  defp validate_android_abis_override([]),
    do: {:error, "--abis must include at least one Android ABI"}

  defp validate_android_abis_override(abis) do
    case Enum.reject(abis, &(&1 in @android_abis)) do
      [] ->
        :ok

      bad ->
        {:error,
         "unsupported Android ABI(s): #{Enum.join(bad, ", ")}. Supported: #{Enum.join(@android_abis, ", ")}"}
    end
  end

  defp ios_devices_for(opts, :ios) do
    case Keyword.fetch(opts, :ios_devices) do
      {:ok, devices} when is_list(devices) -> {:ok, devices}
      {:ok, lister} when is_function(lister, 0) -> {:ok, safe_list(lister)}
      _ -> {:ok, safe_list(&DalaDev.Discovery.IOS.list_devices/0)}
    end
  end

  defp ios_devices_for(_opts, _), do: {:ok, []}

  defp android_devices_for(opts, :android) do
    case Keyword.fetch(opts, :android_devices) do
      {:ok, devices} when is_list(devices) -> {:ok, devices}
      {:ok, lister} when is_function(lister, 0) -> {:ok, safe_list(lister)}
      _ -> {:ok, safe_list(&DalaDev.Discovery.Android.list_devices/0)}
    end
  end

  defp android_devices_for(_opts, _), do: {:ok, []}

  defp safe_list(fun) do
    fun.()
  rescue
    _ -> []
  end

  defp resolve_env_name(%{target: target}) when is_binary(target),
    do: {:ok, target, :explicit_target}

  defp resolve_env_name(%{device: device, platform: :ios, ios_devices: devices})
       when is_binary(device) do
    if ios_device?(device, devices) and ios_physical_udid?(device, devices) do
      {:ok, "ios-device", :device}
    else
      {:ok, "ios-simulator", :device}
    end
  end

  defp resolve_env_name(%{device: device, platform: :android, android_devices: devices})
       when is_binary(device) do
    case Enum.find(devices, &DalaDev.Device.match_id?(&1, device)) do
      %{type: :emulator} ->
        {:ok, "android-emulator", :device}

      %{type: :physical} ->
        {:ok, "android-device", :device}

      nil ->
        if android_emulator_serial?(device) do
          {:ok, "android-emulator", :device}
        else
          {:ok, "android-device", :device}
        end
    end
  end

  defp resolve_env_name(%{platform: :android, android_devices: devices}) do
    types = devices |> Enum.map(& &1.type) |> Enum.uniq()

    case types do
      [] ->
        {:ok, "android-device", :default}

      [:emulator] ->
        {:ok, "android-emulator", :connected_device}

      [:physical] ->
        {:ok, "android-device", :connected_device}

      _ ->
        {:error,
         "Ambiguous connected Android devices (emulator and physical present): " <>
           describe_devices(devices) <>
           ". Pass --target android-emulator|android-device or --device <id>."}
    end
  end

  defp resolve_env_name(%{platform: :ios, ios_devices: devices}) do
    physical =
      Enum.filter(devices, &(&1.type == :physical and &1.status in [:connected, :discovered]))

    simulators = Enum.filter(devices, &(&1.type == :simulator and &1.status == :booted))

    cond do
      physical != [] and simulators != [] ->
        {:error,
         "Ambiguous connected iOS devices (simulator and physical present): " <>
           describe_devices(physical ++ simulators) <>
           ". Pass --target ios-simulator|ios-device or --device <id>."}

      physical != [] ->
        {:ok, "ios-device", :connected_device}

      true ->
        {:ok, "ios-simulator", :default}
    end
  end

  defp describe_devices(devices) do
    devices
    |> Enum.map(fn d -> "#{d.type}:#{d.serial}" end)
    |> Enum.join(", ")
  end

  defp android_emulator_serial?(serial) when is_binary(serial) do
    String.starts_with?(serial, "emulator-") or String.starts_with?(serial, "localhost:")
  end

  defp build_env_selection("android-device", reason, ctx) do
    abis = ctx.android_abis_override || ["arm64-v8a", "armeabi-v7a"]
    {:ok, env_map("android-device", :android, abis, nil, reason, ctx.device)}
  end

  defp build_env_selection("android-emulator", reason, ctx) do
    abis =
      ctx.android_abis_override ||
        [default_android_emulator_abi(ctx.android_devices, ctx.host_arch)]

    {:ok, env_map("android-emulator", :android, abis, nil, reason, ctx.device)}
  end

  defp build_env_selection("ios-simulator", reason, ctx) do
    arch = ctx.ios_sim_arch || default_ios_sim_arch(ctx.host_arch)
    {:ok, env_map("ios-simulator", :ios, nil, arch, reason, ctx.device)}
  end

  defp build_env_selection("ios-device", reason, ctx) do
    {:ok, env_map("ios-device", :ios, nil, "arm64", reason, ctx.device)}
  end

  defp env_map(env, platform, abis, arch, reason, device) do
    otp_targets = otp_targets_for(env, abis, arch)
    gradle_env = gradle_env_for(env, abis)
    script_env = script_env_for(env, arch)

    %{
      env: env,
      platform: platform,
      abis: abis,
      arch: arch,
      otp_targets: otp_targets,
      gradle_env: gradle_env,
      script_env: script_env,
      device: device,
      reason: reason
    }
  end

  defp otp_targets_for("android-device", abis, _arch),
    do: Enum.map(abis, &android_abi_to_otp_target/1)

  defp otp_targets_for("android-emulator", abis, _arch),
    do: Enum.map(abis, &android_abi_to_otp_target/1)

  defp otp_targets_for("ios-simulator", _abis, _arch), do: ["ios-sim"]
  defp otp_targets_for("ios-device", _abis, _arch), do: ["ios-device"]

  @doc false
  @spec android_abi_to_otp_target(String.t()) :: String.t() | nil
  def android_abi_to_otp_target("arm64-v8a"), do: "android-arm64"
  def android_abi_to_otp_target("armeabi-v7a"), do: "android-arm32"
  def android_abi_to_otp_target("x86_64"), do: "android-x86_64"
  def android_abi_to_otp_target("x86"), do: "android-x86"
  def android_abi_to_otp_target(_), do: nil

  @doc false
  @spec otp_target_for_android_abi(String.t()) :: String.t() | nil
  def otp_target_for_android_abi(abi), do: android_abi_to_otp_target(abi)

  defp gradle_env_for(env, abis) when env in ["android-emulator", "android-device"] do
    [{"DALA_BUILD_ENV", env}, {"DALA_ANDROID_ABIS", Enum.join(abis || [], ",")}]
  end

  defp gradle_env_for(_env, _abis), do: []

  defp script_env_for("ios-simulator", arch),
    do: [{"DALA_BUILD_ENV", "ios-simulator"}, {"DALA_IOS_SIM_ARCH", arch}]

  defp script_env_for("ios-device", _arch), do: [{"DALA_BUILD_ENV", "ios-device"}]
  defp script_env_for(_env, _arch), do: []

  defp default_android_emulator_abi(devices, host_arch) do
    case Enum.find(devices, &(&1.type == :emulator)) do
      %{serial: serial} ->
        abi = android_emulator_abi(serial)
        if abi in @android_abis, do: abi, else: default_android_abi_for_host(host_arch)

      _ ->
        default_android_abi_for_host(host_arch)
    end
  end

  defp android_emulator_abi(serial) do
    # best-effort, injectable via no side effects beyond adb; safe to fail closed
    case DalaDev.Utils.run_adb_with_timeout(
           ["-s", serial, "shell", "getprop", "ro.product.cpu.abi"],
           2000
         ) do
      {:ok, {out, 0}} -> String.trim(out)
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp default_android_abi_for_host(host_arch) do
    case host_arch do
      arch when arch in ["aarch64", "arm64"] -> "arm64-v8a"
      "x86_64" -> "x86_64"
      _ -> "x86_64"
    end
  end

  defp default_ios_sim_arch(host_arch) do
    case host_arch do
      arch when arch in ["aarch64", "arm64"] -> "arm64"
      "x86_64" -> "x86_64"
      _ -> "arm64"
    end
  end

  @doc false
  @spec host_arch() :: String.t()
  def host_arch do
    :erlang.system_info(:system_architecture) |> List.to_string() |> String.split("-") |> hd()
  end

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
