defmodule DalaDev.Connector do
  @moduledoc """
  Orchestrates device discovery, tunnel setup, app restart, and node connection.
  """

  alias DalaDev.{Device, Diagnostic, Tunnel}
  alias DalaDev.Connect.{Report, Result}
  alias DalaDev.Discovery.{Android, IOS}

  @android_activity ".MainActivity"
  @default_timeout 25_000
  @connect_interval 500

  defp sys_cmd(cmd, args, opts) do
    runner = Process.get(:dala_connector_sys_cmd, &System.cmd/3)

    try do
      runner.(cmd, args, opts)
    rescue
      e in ErlangError ->
        case e.original do
          :enoent -> {"executable not found: #{cmd}", 127}
          other -> {"command failed: #{inspect(other)}", 127}
        end

      e ->
        {Exception.message(e), 127}
    end
  end

  defp bundle_id, do: DalaDev.Config.bundle_id()
  defp android_package, do: bundle_id()
  defp ios_bundle_id, do: bundle_id()

  @doc """
  Discovers all connected devices, sets up tunnels, restarts apps, and waits
  for Erlang nodes to come online.

  Returns {connected, failed} lists of %Device{}.
  """
  @spec connect_all(keyword()) :: {[Device.t()], [Device.t()]}
  def connect_all(opts \\ []) do
    report = connect_all_report(opts)
    connected = Enum.map(report.connected, & &1.device) |> Enum.reject(&is_nil/1)
    failed = Enum.map(report.failed, & &1.device) |> Enum.reject(&is_nil/1)
    {connected, failed}
  end

  @spec connect_all_report(keyword()) :: Report.t()
  def connect_all_report(opts \\ []) do
    cookie = Keyword.get(opts, :cookie, :dala_secret)
    device_filter = Keyword.get(opts, :device)

    timeout_ms =
      normalize_timeout_ms(
        Keyword.get(opts, :timeout_ms, Keyword.get(opts, :timeout, @default_timeout))
      )

    node_name = Keyword.get(opts, :name, :"dala_dev@127.0.0.1")
    node_name = normalize_node_name(node_name)

    DalaDev.Output.step("Scanning for devices")
    DalaDev.Output.info("")

    discover = Keyword.get(opts, :discover, &discover_all/0)
    devices = discover.()

    {matched, filter_diag} = apply_device_filter(devices, device_filter)

    cond do
      filter_diag != nil ->
        DalaDev.Output.error(filter_diag.summary)
        if filter_diag.detail, do: DalaDev.Output.info("  #{filter_diag.detail}")
        Enum.each(List.wrap(filter_diag.remediation), &DalaDev.Output.hint/1)

        Report.new([
          Result.new(nil, :error, :discovery, filter_diag,
            target: device_filter,
            platform: :unknown
          )
        ])

      true ->
        {usable, skipped_results} = split_usable(matched)

        print_discovered(matched)
        Enum.each(skipped_results, &print_skipped/1)

        if usable == [] do
          no_target_diag =
            Diagnostic.error("connect.targets.none", "No usable connect targets found",
              detail: no_target_detail(matched, skipped_results, device_filter),
              remediation: no_target_remediation(),
              data: %{device: device_filter}
            )

          DalaDev.Output.warn("No usable devices found.")
          DalaDev.Output.hint("Run `mix dala.devices` to diagnose connection issues")

          Report.new(
            skipped_results ++
              [
                Result.new(nil, :error, :discovery, no_target_diag,
                  target: device_filter || "all",
                  platform: :unknown
                )
              ]
          )
        else
          preflight = run_preflight(usable, opts)

          case Enum.filter(preflight, &(&1.severity == :error)) do
            errors when errors != [] ->
              Enum.each(errors, fn d ->
                DalaDev.Output.error(d.summary)
                Enum.each(List.wrap(d.remediation), &DalaDev.Output.hint/1)
              end)

              Report.new([], preflight: preflight, diagnostics: errors)

            _ ->
              run_connect(usable, skipped_results, preflight, cookie, timeout_ms, node_name, opts)
          end
        end
    end
  end

  defp run_connect(usable, skipped_results, preflight, cookie, timeout_ms, node_name, opts) do
    setup_tunnels_fn = Keyword.get(opts, :setup_tunnels, &setup_tunnels/1)
    {tunneled, failed_tunnel_devices} = setup_tunnels_fn.(usable)

    tunnel_failures = Enum.map(failed_tunnel_devices, &tunnel_failure_result/1)

    kill_stale = Keyword.get(opts, :kill_stale_fn, &kill_stale_simulator_apps/1)
    kill_stale.(tunneled)

    restart = Keyword.get(opts, :restart_app, &restart_app/1)
    {restart_ok, restart_failures} = restart_devices(tunneled, restart)

    ensure_dist = Keyword.get(opts, :ensure_dist, &ensure_local_dist/1)
    dist_diag = ensure_dist_safe(ensure_dist, cookie, node_name)

    enable_ax =
      Keyword.get(opts, :enable_accessibility, fn d -> IOS.enable_accessibility(d.serial) end)

    restart_ok
    |> Enum.filter(&(&1.platform == :ios))
    |> Enum.each(fn d -> safe_call(fn -> enable_ax.(d) end) end)

    DalaDev.Output.info("\n  Waiting for nodes...")

    wait_for_nodes_fn =
      Keyword.get(opts, :wait_for_nodes, fn t, c -> wait_for_nodes(t, c, timeout_ms) end)

    {connected_devices, failed_wait_devices} =
      call_wait(wait_for_nodes_fn, restart_ok, cookie, timeout_ms)

    wait_failures = Enum.map(failed_wait_devices, &wait_failure_result(&1, timeout_ms))

    connected_results =
      Enum.map(connected_devices, fn d ->
        Result.new(
          d,
          :ok,
          :wait,
          Diagnostic.ok("connect.target.ok", "Connected to #{d.node || d.name || d.serial}",
            data: %{platform: d.platform, target: d.serial, node: d.node, phase: :wait}
          )
        )
      end)

    all_failed = tunnel_failures ++ restart_failures ++ wait_failures

    Enum.each(all_failed, fn r ->
      DalaDev.Output.error("  #{r.name || r.target}: #{r.diagnostic.summary}")
      if r.diagnostic.detail, do: DalaDev.Output.info("    #{r.diagnostic.detail}")
      Enum.each(List.wrap(r.diagnostic.remediation), &DalaDev.Output.hint/1)
    end)

    if connected_results != [] do
      DalaDev.Output.success("Connected cluster (#{length(connected_results)} node(s)):")

      Enum.each(connected_devices, fn d ->
        DalaDev.Output.info("  ✓ #{d.node}  [port #{d.dist_port}]")
      end)
    end

    dist_diags = if dist_diag, do: [dist_diag], else: []

    Report.new(connected_results ++ all_failed ++ skipped_results,
      preflight: preflight,
      diagnostics: dist_diags
    )
  end

  defp call_wait(fun, devices, cookie, timeout_ms) do
    cond do
      is_function(fun, 3) -> fun.(devices, cookie, timeout_ms)
      is_function(fun, 2) -> fun.(devices, cookie)
      true -> wait_for_nodes(devices, cookie, timeout_ms)
    end
  end

  defp normalize_timeout_ms(timeout) when is_integer(timeout) and timeout > 0 and timeout < 1000,
    do: timeout * 1000

  defp normalize_timeout_ms(timeout) when is_integer(timeout) and timeout > 0, do: timeout
  defp normalize_timeout_ms(_), do: @default_timeout

  defp normalize_node_name(name) when is_atom(name), do: name

  defp normalize_node_name(name) when is_binary(name) do
    if String.contains?(name, "@"), do: String.to_atom(name), else: :"#{name}@127.0.0.1"
  end

  defp normalize_node_name(_), do: :"dala_dev@127.0.0.1"

  defp apply_device_filter(devices, nil), do: {devices, nil}

  defp apply_device_filter(devices, id) do
    matched = Enum.filter(devices, &Device.match_id?(&1, id))

    if matched == [] do
      available = Enum.map(devices, &(&1.serial || &1.name)) |> Enum.reject(&is_nil/1)

      {[],
       Diagnostic.error("connect.target.not_found", "No device matched #{inspect(id)}",
         detail:
           if(available == [],
             do: "No devices were discovered.",
             else: "Available targets: #{Enum.join(available, ", ")}"
           ),
         remediation: [
           "Run `mix dala.devices` to list available device IDs.",
           "Pass a matching --device id."
         ],
         data: %{device_id: id, available: available}
       )}
    else
      {matched, nil}
    end
  end

  defp split_usable(devices) do
    Enum.reduce(devices, {[], []}, fn d, {usable, skipped} ->
      if d.status == :unauthorized do
        {usable,
         skipped ++
           [
             Result.new(
               d,
               :skipped,
               :discovery,
               Diagnostic.warn(
                 "connect.target.unauthorized",
                 "Device #{d.name || d.serial} is unauthorized",
                 detail: "ADB sees the device but USB debugging is not authorized.",
                 remediation: [
                   "Accept the USB debugging prompt on the device.",
                   "Run `adb devices` and confirm the device shows as 'device'."
                 ],
                 data: %{platform: d.platform, target: d.serial, phase: :discovery}
               )
             )
           ]}
      else
        {usable ++ [d], skipped}
      end
    end)
  end

  defp run_preflight(usable, opts) do
    hook =
      Keyword.get(opts, :preflight) ||
        Application.get_env(:dala_dev, :connect_task_hooks, %{})[:preflight]

    cond do
      hook == false or Keyword.get(opts, :skip_preflight) == true ->
        []

      is_list(hook) ->
        hook

      is_function(hook, 1) ->
        hook.(usable)

      is_function(hook, 0) ->
        hook.()

      # Preserve legacy test behavior: injected discover/setup hooks mean tests control the flow.
      Keyword.has_key?(opts, :discover) ->
        []

      true ->
        platforms = usable |> Enum.map(& &1.platform) |> Enum.uniq()
        DalaDev.Doctor.preflight(platforms, [])
    end
  rescue
    e ->
      [
        Diagnostic.error("connect.preflight.exception", "Connect preflight crashed",
          detail: Exception.message(e),
          remediation: ["Run `mix dala.doctor` manually."]
        )
      ]
  end

  defp restart_devices(devices, restart_fun) do
    Enum.reduce(devices, {[], []}, fn device, {ok, failed} ->
      case restart_device(device, restart_fun) do
        {:ok, d} -> {ok ++ [d], failed}
        {:error, d, diag} -> {ok, failed ++ [Result.new(d, :error, :restart, diag)]}
      end
    end)
  end

  defp restart_device(device, restart_fun) do
    result = safe_call(fn -> restart_fun.(device) end)

    case result do
      {:ok, _} ->
        {:ok, device}

      :ok ->
        {:ok, device}

      {_, 0} ->
        {:ok, device}

      {:error, reason} ->
        restart_error(device, reason)

      {output, code} when is_integer(code) and code != 0 ->
        restart_error(device, %{output: output, exit_code: code})

      other ->
        {:ok, other_device_or(device, other)}
    end
  end

  defp other_device_or(_default, %Device{} = d), do: d
  defp other_device_or(default, _), do: default

  defp restart_error(device, reason) do
    {detail, exit_code, output} = normalize_reason(reason)
    phase = if(device.platform == :ios, do: :launch, else: :restart)
    bundle = if(device.platform == :ios, do: ios_bundle_id(), else: android_package())

    diag =
      Diagnostic.error(
        "connect.#{phase}.failed",
        "Failed to #{phase} app on #{device.name || device.serial}",
        detail: detail,
        remediation: restart_remediation(device, bundle),
        data: %{
          platform: device.platform,
          target: device.serial,
          phase: phase,
          exit_code: exit_code,
          output: output_excerpt(output)
        }
      )

    {:error, %{device | status: :error, error: detail}, diag}
  end

  defp restart_remediation(%Device{platform: :ios, type: :simulator} = d, bundle) do
    [
      "Install or rebuild the app for the simulator: `mix dala.deploy --native --ios --device #{d.serial}`.",
      "Confirm the simulator is booted and the bundle id is #{bundle}."
    ]
  end

  defp restart_remediation(%Device{platform: :ios} = d, bundle) do
    [
      "Install or rebuild the app on the device: `mix dala.deploy --native --ios --device #{d.serial}`.",
      "Confirm the bundle id is #{bundle} and the device is reachable (USB/WiFi/Tailscale).",
      "If the node name depends on network state, relaunch the app on the device."
    ]
  end

  defp restart_remediation(%Device{} = d, bundle) do
    [
      "Ensure package #{bundle} is installed: `mix dala.deploy --native --android --device #{d.serial}`.",
      "Run `mix dala.doctor` to verify adb/device connectivity."
    ]
  end

  defp tunnel_failure_result(%Device{} = d) do
    {detail, exit_code, output} = normalize_reason(d.error)

    Result.new(
      %{d | status: :error, error: detail},
      :error,
      :tunnel,
      Diagnostic.error("connect.tunnel.failed", "Tunnel setup failed for #{d.name || d.serial}",
        detail: detail,
        remediation: [
          "Check adb/iproxy connectivity.",
          "Run `mix dala.devices` and `mix dala.doctor --section Tools`."
        ],
        data: %{
          platform: d.platform,
          target: d.serial,
          phase: :tunnel,
          exit_code: exit_code,
          output: output_excerpt(output)
        }
      )
    )
  end

  defp wait_failure_result(%Device{} = d, timeout_ms) do
    {detail, exit_code, output} = normalize_reason(d.error || "timed out waiting for #{d.node}")

    Result.new(
      %{d | status: :error, error: detail},
      :error,
      :wait,
      Diagnostic.error("connect.wait.timeout", "Node did not connect for #{d.name || d.serial}",
        detail: detail,
        remediation: wait_remediation(d, timeout_ms),
        data: %{
          platform: d.platform,
          target: d.serial,
          node: d.node,
          phase: :wait,
          timeout_ms: timeout_ms,
          exit_code: exit_code,
          output: output_excerpt(output)
        }
      )
    )
  end

  defp wait_remediation(%Device{platform: :android} = d, timeout_ms) do
    [
      "Waited #{div(timeout_ms, 1000)}s for #{d.node}. Confirm the app is installed: `mix dala.deploy --native --android --device #{d.serial}`.",
      "Android distribution starts a few seconds after launch; check logs with `mix dala.logs --device #{d.serial}`."
    ]
  end

  defp wait_remediation(%Device{platform: :ios, type: :simulator} = d, timeout_ms) do
    [
      "Waited #{div(timeout_ms, 1000)}s for #{d.node}. Confirm the app is installed on the simulator: `mix dala.deploy --native --ios --device #{d.serial}`.",
      "Ensure the simulator is booted and the bundle id is correct."
    ]
  end

  defp wait_remediation(%Device{platform: :ios} = d, timeout_ms) do
    [
      "Waited #{div(timeout_ms, 1000)}s for #{d.node}. Check iPhone network reachability (USB/WiFi/Tailscale).",
      "Relaunch the app on the device if network state changed, then retry `mix dala.connect`."
    ]
  end

  defp wait_remediation(_d, timeout_ms) do
    ["Waited #{div(timeout_ms, 1000)}s. Run `mix dala.doctor` and retry."]
  end

  defp normalize_reason(%{output: output, exit_code: code}),
    do: {"command exited #{code}", code, output}

  defp normalize_reason({output, code}) when is_integer(code),
    do: {"command exited #{code}: #{String.trim(to_string(output))}", code, output}

  defp normalize_reason(reason) when is_binary(reason), do: {reason, nil, reason}
  defp normalize_reason(reason), do: {inspect(reason), nil, inspect(reason)}

  defp output_excerpt(nil), do: nil
  defp output_excerpt(output) when is_binary(output), do: output |> String.slice(0, 2000)
  defp output_excerpt(other), do: inspect(other) |> String.slice(0, 2000)

  defp ensure_dist_safe(ensure_dist, cookie, node_name) do
    result =
      cond do
        is_function(ensure_dist, 2) ->
          ensure_dist.(cookie, node_name)

        is_function(ensure_dist, 1) and node_name == :"dala_dev@127.0.0.1" ->
          ensure_dist.(cookie)

        is_function(ensure_dist, 1) ->
          # Legacy hook doesn't accept name; start distribution ourselves so --name is honored.
          ensure_local_dist(cookie, node_name)

        true ->
          ensure_local_dist(cookie, node_name)
      end

    case result do
      {:warn, %Diagnostic{} = d} -> d
      _ -> nil
    end
  rescue
    e in Mix.Error ->
      DalaDev.Output.error(Exception.message(e))
      reraise e, __STACKTRACE__
  end

  defp print_skipped(%Result{diagnostic: diag}) do
    DalaDev.Output.warn("  Skipped: #{diag.summary}")
    if is_binary(diag.detail) and diag.detail != "", do: DalaDev.Output.info("    #{diag.detail}")
    Enum.each(List.wrap(diag.remediation), &DalaDev.Output.hint/1)
  end

  defp no_target_detail(matched, skipped_results, device_filter) do
    cond do
      device_filter && matched == [] -> "No discovered device matched #{inspect(device_filter)}."
      skipped_results != [] -> "Devices were discovered but none were usable."
      true -> "No devices were discovered."
    end
  end

  defp no_target_remediation do
    [
      "Run `mix dala.devices` to diagnose connection issues.",
      "Connect a device or start a simulator, then retry."
    ]
  end

  defp safe_call(fun) do
    fun.()
  rescue
    e -> {:error, Exception.message(e)}
  catch
    kind, reason -> {:error, "#{kind}: #{inspect(reason)}"}
  end

  # ── existing internals kept for compatibility ────────────────────────────────

  defp discover_all do
    android = Android.list_devices()
    ios = IOS.list_devices()
    android ++ ios
  end

  defp setup_tunnels(devices) do
    # Track index per platform to assign unique ports
    devices
    |> Enum.with_index()
    |> Enum.reduce({[], []}, fn {device, idx}, {ok, fail} ->
      IO.write("  #{device.name || device.serial}  →  tunneling...")

      case Tunnel.setup(device, idx) do
        {:ok, d} ->
          DalaDev.Output.info(" done")
          {ok ++ [d], fail}

        {:error, reason} ->
          DalaDev.Output.info(" failed")
          {ok, fail ++ [%{device | status: :error, error: reason}]}
      end
    end)
  end

  # Kill any app processes running in simulators that are NOT in our current
  # tunneled set. A stale BEAM from a previous session holds its EPMD slot,
  # blocking new instances of the same node name from registering.
  defp kill_stale_simulator_apps(tunneled) do
    active =
      tunneled
      |> Enum.filter(&(&1.platform == :ios && &1.type == :simulator))
      |> Enum.map(& &1.serial)
      |> MapSet.new()

    case sys_cmd("pgrep", ["-fl", bundle_id()], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.each(fn line ->
          with [pid_str | _] <- String.split(line, " ", parts: 2),
               {pid, ""} <- Integer.parse(pid_str),
               [_, udid] <- Regex.run(Regex.compile!("/Devices/([0-9A-F-]{36})/", "i"), line),
               false <- MapSet.member?(active, udid) do
            sys_cmd("kill", ["-9", to_string(pid)], stderr_to_stdout: true)
          end
        end)

      _ ->
        :ok
    end

    :timer.sleep(300)
  end

  defp restart_app(%Device{platform: :android, serial: serial, dist_port: port}) do
    IO.write("  Restarting app on #{serial}...")
    Android.restart_app(serial, android_package(), @android_activity, dist_port: port)
    DalaDev.Output.info(" done")
  end

  defp restart_app(%Device{platform: :ios, type: :physical, serial: udid}) do
    IO.write("  Restarting app on #{udid}...")
    # dala_beam.m discovers the USB link-local IP via getifaddrs() — no env vars needed.
    IOS.restart_app_physical(udid, ios_bundle_id())
    DalaDev.Output.info(" done")
  end

  defp restart_app(%Device{platform: :ios, serial: udid, dist_port: port}) do
    IO.write("  Restarting app on #{udid}...")
    IOS.terminate_app(udid, ios_bundle_id())
    :timer.sleep(500)
    IOS.launch_app(udid, ios_bundle_id(), dist_port: port)
    DalaDev.Output.info(" done")
  end

  # Backward-compatible 1-arity entrypoint.
  defp ensure_local_dist(cookie), do: ensure_local_dist(cookie, :"dala_dev@127.0.0.1")

  defp ensure_local_dist(cookie, node_name) do
    cond do
      Node.alive?() and Node.self() == node_name ->
        Node.set_cookie(cookie)
        :ok

      Node.alive?() ->
        Node.set_cookie(cookie)

        DalaDev.Output.warn(
          "  Local distribution already running as #{Node.self()} (requested #{node_name}); keeping existing node."
        )

        {:warn,
         Diagnostic.warn(
           "connect.dist.name_mismatch",
           "Local distribution name differs from requested name",
           detail: "Running as #{Node.self()}, requested #{node_name}.",
           remediation: ["Restart the local node if you need the requested name."],
           data: %{
             phase: :distribution,
             requested: to_string(node_name),
             actual: to_string(Node.self())
           }
         )}

      true ->
        start_epmd()
        handle_dist_start(Node.start(node_name, :longnames), cookie, node_name)
    end
  end

  # Attempt to start EPMD in daemon mode. Safe to call when already running —
  # epmd -daemon exits 0 immediately in that case.
  # Public for testing.
  @doc false
  @spec start_epmd() :: {String.t(), non_neg_integer()} | :ok
  def start_epmd do
    sys_cmd("epmd", ["-daemon"], stderr_to_stdout: true)
  rescue
    # epmd not in PATH — Node.start will surface a clear error
    _ -> :ok
  end

  # Handle the return value of Node.start/2.
  # Public for testing.
  @doc false
  @spec handle_dist_start({:ok, term()} | {:error, term()}, atom()) :: :ok
  def handle_dist_start(result, cookie),
    do: handle_dist_start(result, cookie, :"dala_dev@127.0.0.1")

  @doc false
  @spec handle_dist_start({:ok, term()} | {:error, term()}, atom(), atom()) :: :ok
  def handle_dist_start({:ok, _}, cookie, _name), do: Node.set_cookie(cookie)

  def handle_dist_start({:error, {:already_started, _}}, cookie, _name),
    do: Node.set_cookie(cookie)

  def handle_dist_start({:error, reason}, _cookie, name) do
    Mix.raise("""
    Failed to start Erlang distribution (#{name}): #{inspect(reason)}

    EPMD (Erlang Port Mapper Daemon) may not be running or reachable.
    Try starting it manually:

        epmd -daemon

    Then retry: mix dala.connect
    Run `mix dala.doctor` for a full environment diagnosis.
    """)
  end

  defp wait_for_nodes(devices, cookie, timeout_ms) do
    # Start all connection attempts in parallel so slow starters (simulators
    # that need ~20s to boot their BEAM) don't consume the other devices' budget.
    # Total wall time = max(individual connect times), not sum.
    tasks =
      Enum.map(devices, fn device ->
        {device, Task.async(fn -> wait_for_node(device.node, cookie, timeout_ms, timeout_ms) end)}
      end)

    Enum.reduce(tasks, {[], []}, fn {device, task}, {ok, fail} ->
      IO.write("  #{device.node} ...")

      case Task.await(task, timeout_ms + 2_000) do
        :ok ->
          DalaDev.Output.info(" done")
          {ok ++ [%{device | status: :connected}], fail}

        {:error, reason} ->
          DalaDev.Output.info(" failed")
          {ok, fail ++ [%{device | status: :error, error: reason}]}
      end
    end)
  end

  defp wait_for_node(node, _cookie, timeout, total) when timeout <= 0 do
    {:error, "timed out waiting for #{node} after #{div(total, 1000)}s"}
  end

  defp wait_for_node(node, cookie, timeout, total) do
    Node.set_cookie(node, cookie)

    case Node.connect(node) do
      true ->
        :ok

      false ->
        :timer.sleep(@connect_interval)
        wait_for_node(node, cookie, timeout - @connect_interval, total)

      :ignored ->
        {:error, "local node not alive (distribution not started)"}
    end
  end

  defp print_discovered(devices) do
    android = Enum.filter(devices, &(&1.platform == :android))
    ios = Enum.filter(devices, &(&1.platform == :ios))

    if android != [] do
      DalaDev.Output.info("  Android")

      Enum.each(android, fn d ->
        status = if d.status == :unauthorized, do: "unauthorized", else: "found"

        DalaDev.Output.info("  ├── #{d.name || d.serial}  #{d.serial}  #{status}")

        if d.status == :unauthorized,
          do: DalaDev.Output.error("  │   #{d.error}")
      end)
    end

    if ios != [] do
      DalaDev.Output.info("  iOS")

      Enum.each(ios, fn d ->
        DalaDev.Output.info("  ├── #{d.name || d.serial}  #{d.serial}  found")
      end)
    end

    DalaDev.Output.info("")
  end
end
