defmodule DalaDev.Deployer do
  @moduledoc """
  Pushes compiled BEAM files from `_build/dev/lib/*/ebin/` to connected devices.

  Does NOT rebuild APKs or recompile native code — that's `deploy.sh` (first-time setup).
  Use this for day-to-day code iteration: edit Elixir → `mix dala.deploy` → code running.

  ## Transport selection

  **Erlang dist (preferred)**: when a device node is already reachable via Erlang
  distribution, BEAMs are hot-loaded via RPC. No restart needed — modules are
  loaded in place exactly like `nl/1` in IEx.

  **adb push / cp (fallback)**: when no dist connection exists (first deploy, app not
  running), falls back to the traditional push-then-restart path.
  """

  alias DalaDev.Discovery.{Android, IOS}
  alias DalaDev.{Device, Diagnostic, Tunnel}
  alias DalaDev.Deploy.{Report, Result}

  @doc """
  Discovers devices, pushes BEAMs, and optionally restarts apps.
  Returns `{deployed, failed}` lists of `%Device{}`.
  """
  @spec deploy_all(keyword()) :: {[Device.t()], [Device.t()]}
  def deploy_all(opts \\ []) do
    report = deploy_all_report(opts)
    deployed = Enum.map(report.deployed, & &1.device) |> Enum.reject(&is_nil/1)
    failed = Enum.map(report.failed, & &1.device) |> Enum.reject(&is_nil/1)
    {deployed, failed}
  end

  @doc """
  Discovers devices and deploys, returning a structured report.

  Includes usable deployed/failed targets and skipped/unavailable targets with
  diagnostics. Preserves `deploy_all/1` compatibility via wrapper.
  """
  @spec deploy_all_report(keyword()) :: Report.t()
  def deploy_all_report(opts \\ []) do
    restart = Keyword.get(opts, :restart, true)
    platforms = Keyword.get(opts, :platforms, [:android, :ios])
    force_fs = Keyword.get(opts, :force_fs, false)
    device_id = Keyword.get(opts, :device, nil)
    ios_device_id = Keyword.get(opts, :ios_device, nil)
    beam_flags = Keyword.get(opts, :beam_flags, nil)
    beam_dirs = Keyword.get(opts, :beam_dirs, collect_beam_dirs())

    discover_android = Keyword.get(opts, :discover_android, fn -> Android.list_devices() end)
    discover_ios = Keyword.get(opts, :discover_ios, fn -> IOS.list_devices() end)

    android_all =
      if :android in platforms, do: safe_discover(discover_android, :android), else: []

    ios_all = if :ios in platforms, do: safe_discover(discover_ios, :ios), else: []

    {android_usable, android_skipped, android_filter_diag} =
      if :android in platforms,
        do: select_targets(android_all, device_id, :android),
        else: {[], [], nil}

    {ios_usable, ios_skipped, ios_filter_diag} =
      if :ios in platforms,
        do: select_targets(ios_all, ios_device_id || device_id, :ios),
        else: {[], [], nil}

    skipped_results = android_skipped ++ ios_skipped
    filter_diags = Enum.reject([android_filter_diag, ios_filter_diag], &is_nil/1)

    usable = android_usable ++ ios_usable

    cond do
      filter_diags != [] ->
        Enum.each(filter_diags, fn diag ->
          DalaDev.Output.error(diag.summary)

          if is_binary(diag.detail) and diag.detail != "",
            do: DalaDev.Output.info("  #{diag.detail}")

          Enum.each(List.wrap(diag.remediation), &DalaDev.Output.hint/1)
        end)

        # Unknown device filter is an explicit error.
        results =
          skipped_results ++
            Enum.map(filter_diags, fn diag ->
              Result.new(nil, :error, :discovery, diag.data[:platform] || :unknown, diag,
                target: diag.data[:device_id]
              )
            end)

        Report.new(results, diagnostics: filter_diags)

      usable == [] ->
        results =
          skipped_results ++
            [
              Result.new(
                nil,
                :error,
                :discovery,
                :unknown,
                Diagnostic.error("deploy.targets.none", "No usable deploy targets found",
                  detail:
                    no_usable_detail(
                      platforms,
                      device_id,
                      android_all ++ ios_all,
                      skipped_results
                    ),
                  remediation: no_usable_remediation(platforms, device_id),
                  data: %{platforms: Enum.map(platforms, &Atom.to_string/1), device_id: device_id}
                ), target: device_id || "all")
            ]

        maybe_print_no_targets(results)
        Report.new(results)

      true ->
        DalaDev.Output.info(
          "  Pushing #{count_beams(beam_dirs)} BEAM file(s) to #{length(usable)} device(s)..."
        )

        Enum.each(skipped_results, &print_skipped/1)

        dist_nodes = if force_fs, do: [], else: connect_dist(usable)

        deploy_results =
          usable
          |> Enum.with_index()
          |> Enum.map(fn {device, idx} ->
            deploy_one(
              device,
              idx,
              beam_dirs,
              restart,
              dist_port_for(device, idx),
              dist_nodes,
              beam_flags
            )
          end)

        Report.new(deploy_results ++ skipped_results)
    end
  end

  defp deploy_one(device, _idx, beam_dirs, restart, dist_port, dist_nodes, beam_flags) do
    start = System.monotonic_time()
    DalaDev.Output.info("  #{device.name || device.serial}  →  pushing...")
    node = Device.node_name(device)

    {method, result} =
      if node in dist_nodes do
        {:dist, push_via_dist(node, device)}
      else
        fallback =
          case device.platform do
            :android ->
              DalaDev.Deploy.Android.deploy(device, beam_dirs,
                restart: restart,
                dist_port: dist_port,
                beam_flags: beam_flags
              )

            :ios ->
              DalaDev.Deploy.Ios.deploy(device, beam_dirs,
                restart: restart,
                dist_port: dist_port,
                beam_flags: beam_flags
              )
          end

        {:fs, fallback}
      end

    elapsed =
      System.convert_time_unit(System.monotonic_time() - start, :native, :millisecond)

    case result do
      {:ok, d} ->
        suffix = if method == :dist, do: " (dist, no restart)", else: ""

        DalaDev.Output.success(
          "  #{device.name || device.serial}#{suffix} (#{DalaDev.Output.format_elapsed(elapsed * 1_000)})"
        )

        stage = if method == :dist, do: :hot_push, else: :deploy

        Result.new(
          d,
          :ok,
          stage,
          d.platform,
          Diagnostic.ok("deploy.target.ok", "Deployed to #{d.name || d.serial}",
            data: %{
              platform: d.platform,
              target: d.serial,
              stage: stage,
              method: method,
              elapsed_ms: elapsed
            }
          ), method: method)

      {:error, reason} ->
        DalaDev.Output.error(
          "  #{device.name || device.serial} (#{DalaDev.Output.format_elapsed(elapsed * 1_000)})"
        )

        DalaDev.Output.error("    #{reason}")

        failed_device = %{device | status: :error, error: reason}
        stage = failure_stage(reason)

        Result.new(
          failed_device,
          :error,
          stage,
          device.platform,
          Diagnostic.error(
            "deploy.target.failed",
            "Deploy failed for #{device.name || device.serial}",
            detail: to_string(reason),
            remediation: remediation_for_reason(reason, device),
            data: %{
              platform: device.platform,
              target: device.serial,
              stage: stage,
              method: method,
              elapsed_ms: elapsed
            }
          ), method: method)
    end
  end

  defp dist_port_for(_device, idx), do: Tunnel.dist_port(idx)

  defp select_targets(devices, device_id, platform) do
    {usable, skipped} =
      Enum.split_with(devices, fn d -> usable_target?(d) end)

    skipped_results = Enum.map(skipped, &skipped_target_result(&1, platform))

    case filter_by_device_id_structured(usable ++ skipped, device_id, platform) do
      {:ok, _filtered} ->
        # keep skipped only if they matched the filter (or no filter)
        filtered_skipped =
          Enum.filter(skipped_results, fn r -> device_matches?(r.device, device_id) end)

        filtered_usable = Enum.filter(usable, &device_matches?(&1, device_id))
        {filtered_usable, filtered_skipped, nil}

      {:error, diag} ->
        {[], skipped_results, diag}
    end
  end

  defp usable_target?(%Device{status: :unauthorized}), do: false
  defp usable_target?(%Device{status: :offline}), do: false
  defp usable_target?(_), do: true

  defp device_matches?(_device, nil), do: true
  defp device_matches?(nil, _id), do: false
  defp device_matches?(device, id), do: Device.match_id?(device, id)

  defp filter_by_device_id_structured(devices, nil, _platform), do: {:ok, devices}

  defp filter_by_device_id_structured(devices, id, platform) do
    case Enum.filter(devices, &Device.match_id?(&1, id)) do
      [] ->
        available = Enum.map(devices, &(&1.serial || &1.name)) |> Enum.reject(&is_nil/1)

        {:error,
         Diagnostic.error("deploy.target.not_found", "No device matched #{inspect(id)}",
           detail:
             if(available == [],
               do: "No #{platform} devices were discovered.",
               else: "Available targets: #{Enum.join(available, ", ")}"
             ),
           remediation: [
             "Run `mix dala.devices` to list available device IDs.",
             "Pass a matching --device id."
           ],
           data: %{platform: platform, device_id: id, available: available}
         )}

      matched ->
        {:ok, matched}
    end
  end

  defp skipped_target_result(%Device{status: :unauthorized} = d, _platform) do
    Result.new(
      %{d | status: :unauthorized},
      :skipped,
      :discovery,
      d.platform,
      Diagnostic.warn(
        "deploy.target.unauthorized",
        "Device #{d.name || d.serial} is unauthorized",
        detail: "ADB sees the device but USB debugging is not authorized.",
        remediation: [
          "Accept the USB debugging prompt on the device.",
          "Run `adb devices` and confirm the device shows as 'device'."
        ],
        data: %{platform: d.platform, target: d.serial, reason: "unauthorized"}
      )
    )
  end

  defp skipped_target_result(%Device{status: :offline} = d, _platform) do
    Result.new(
      %{d | status: :offline},
      :skipped,
      :discovery,
      d.platform,
      Diagnostic.warn("deploy.target.offline", "Device #{d.name || d.serial} is offline",
        detail: "The device was discovered but is not currently usable.",
        remediation: [
          "Reconnect the device and verify it is online.",
          "Run `mix dala.devices` to confirm status."
        ],
        data: %{platform: d.platform, target: d.serial, reason: "offline"}
      )
    )
  end

  defp skipped_target_result(%Device{} = d, _platform) do
    reason = d.error || "unavailable"

    Result.new(
      %{d | status: :skipped},
      :skipped,
      :discovery,
      d.platform,
      Diagnostic.warn("deploy.target.skipped", "Device #{d.name || d.serial} was skipped",
        detail: to_string(reason),
        remediation: ["Run `mix dala.devices` for device details."],
        data: %{platform: d.platform, target: d.serial, reason: reason}
      )
    )
  end

  defp safe_discover(fun, platform) do
    fun.()
  rescue
    e ->
      DalaDev.Output.warn("  Device discovery failed for #{platform}: #{Exception.message(e)}")
      []
  end

  defp maybe_print_no_targets(results) do
    if Enum.any?(results, &(&1.status == :skipped)) do
      Enum.each(results, &print_skipped/1)
      DalaDev.Output.error("No usable devices found.")
    else
      DalaDev.Output.warn("No devices found.")
    end

    DalaDev.Output.hint("Run `mix dala.devices` to diagnose connection issues")
  end

  defp print_skipped(%Result{diagnostic: diag}) do
    DalaDev.Output.warn("  Skipped: #{diag.summary}")
    if is_binary(diag.detail) and diag.detail != "", do: DalaDev.Output.info("    #{diag.detail}")
    Enum.each(List.wrap(diag.remediation), &DalaDev.Output.hint/1)
  end

  defp no_usable_detail(_platforms, device_id, _all, skipped_results) do
    cond do
      device_id && skipped_results != [] -> "A matching device was found but is not usable."
      device_id -> "No discovered device matched #{inspect(device_id)}."
      skipped_results != [] -> "Devices were discovered but none were usable."
      true -> "No devices were discovered."
    end
  end

  defp no_usable_remediation(_platforms, device_id) do
    base = ["Run `mix dala.devices` to diagnose connection issues."]
    if device_id, do: ["Check the --device id." | base], else: base
  end

  defp failure_stage(reason) when is_binary(reason) do
    down = String.downcase(reason)

    cond do
      String.contains?(down, "not installed") ->
        :check_app

      String.contains?(down, "otp runtime missing") or String.contains?(down, "erts") ->
        :otp_check

      String.contains?(down, "adb push") or String.contains?(down, "rsync") or
          String.contains?(down, "cp failed") ->
        :push

      String.contains?(down, "install") ->
        :install

      true ->
        :deploy
    end
  end

  defp failure_stage(_), do: :deploy

  defp remediation_for_reason(reason, device) when is_binary(reason) do
    down = String.downcase(reason)

    cond do
      String.contains?(down, "not installed") ->
        ["Run `mix dala.deploy --native --device #{device.serial}` to install the app first."]

      String.contains?(down, "otp runtime missing") ->
        ["Run `mix dala.deploy --native --device #{device.serial}` to provision the OTP runtime."]

      String.contains?(down, "enoent") or String.contains?(down, "not found") ->
        ["Ensure required tools are installed and on PATH.", "Run `mix dala.doctor`."]

      true ->
        [
          "Run `mix dala.doctor` and retry the deploy.",
          "If the app is missing, run `mix dala.deploy --native --device #{device.serial}`."
        ]
    end
  end

  defp remediation_for_reason(_, _device), do: ["Run `mix dala.doctor` and retry the deploy."]

  # ── Dist push ────────────────────────────────────────────────────────────────

  defp connect_dist(devices), do: DalaDev.Deploy.Dist.connect_dist(devices)
  defp push_via_dist(node, device), do: DalaDev.Deploy.Dist.push_via_dist(node, device)

  # ── Helpers ──────────────────────────────────────────────────────────────────

  @doc "Collects BEAM directories from the current build. Public for dry-run."
  @spec collect_beam_dirs() :: [String.t()]
  defdelegate collect_beam_dirs(), to: DalaDev.Deploy.Beams

  @doc "Counts BEAM files in the given dirs. Public for dry-run."
  @spec count_beams([String.t()]) :: non_neg_integer()
  defdelegate count_beams(beam_dirs), to: DalaDev.Deploy.Beams

  # Generates crypto.beam + crypto.app in a temp dir and returns {:ok, dir}.
  # Returns {:error, reason} if erlc is not available.
  @doc false
  @spec generate_crypto_shim() :: {:ok, String.t()} | {:error, term()}
  defdelegate generate_crypto_shim(), to: DalaDev.Deploy.Beams
end
