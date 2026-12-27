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

  ## Platform behaviour

  **Android**: pushes via `adb push` (requires `adb root`, i.e. emulator or debug build),
  or falls back to `adb push` → `/data/local/tmp/` → `run-as tar xf` for real devices.

  **iOS simulator**: copies files locally into `/tmp/otp-ios-sim/beamhello/` (no network
  hop — the simulator shares the Mac filesystem).
  """

  alias DalaDev.Discovery.{Android, IOS}
  alias DalaDev.{Device, Tunnel}


  @doc """
  Discovers devices, pushes BEAMs, and optionally restarts apps.
  Returns `{deployed, failed}` lists of `%Device{}`.
  """
  @spec deploy_all(keyword()) :: {[Device.t()], [Device.t()]}
  def deploy_all(opts \\ []) do
    restart = Keyword.get(opts, :restart, true)
    platforms = Keyword.get(opts, :platforms, [:android, :ios])
    force_fs = Keyword.get(opts, :force_fs, false)
    device_id = Keyword.get(opts, :device, nil)
    ios_device_id = Keyword.get(opts, :ios_device, nil)
    beam_flags = Keyword.get(opts, :beam_flags, nil)
    beam_dirs = collect_beam_dirs()

    android =
      if :android in platforms,
        do:
          Android.list_devices()
          |> Enum.reject(&(&1.status == :unauthorized))
          |> filter_by_device_id(device_id),
        else: []

    ios =
      if :ios in platforms,
        do: IOS.list_devices() |> filter_by_device_id(ios_device_id || device_id),
        else: []

    all = android ++ ios

    if all == [] do
      DalaDev.Output.warn("No devices found.")
      {[], []}
    else
      DalaDev.Output.info(
        "  Pushing #{count_beams(beam_dirs)} BEAM file(s) to #{length(all)} device(s)..."
      )

      # Try Erlang dist first — hot-loads modules with no restart. We set up
      # tunnels and attempt Node.connect for each device; those that respond
      # get BEAMs via RPC, the rest fall back to adb/cp + restart.
      # force_fs: true skips dist and always writes to the filesystem — required
      # after a native build/install where the old BEAM process is dead.
      dist_nodes = if force_fs, do: [], else: connect_dist(all)

      results =
        all
        |> Enum.with_index()
        |> Enum.map(fn {device, idx} ->
          start = System.monotonic_time()
          DalaDev.Output.info("  #{device.name || device.serial}  →  pushing...")
          dist_port = Tunnel.dist_port(idx)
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

              {:adb, fallback}
            end

          elapsed =
            System.convert_time_unit(System.monotonic_time() - start, :native, :millisecond)

          case result do
            {:ok, d} ->
              suffix = if method == :dist, do: " (dist, no restart)", else: ""

              DalaDev.Output.success(
                "  #{device.name || device.serial}#{suffix} (#{DalaDev.Output.format_elapsed(elapsed * 1_000)})"
              )

              {:ok, d}

            {:error, reason} ->
              DalaDev.Output.error(
                "  #{device.name || device.serial} (#{DalaDev.Output.format_elapsed(elapsed * 1_000)})"
              )

              DalaDev.Output.error("    #{reason}")
              {:error, %{device | status: :error, error: reason}}
          end
        end)

      deployed = for {:ok, d} <- results, do: d
      failed = for {:error, d} <- results, do: d
      {deployed, failed}
    end
  end

  # ── Device filtering ─────────────────────────────────────────────────────────

  defp filter_by_device_id(devices, nil), do: devices

  defp filter_by_device_id(devices, id) do
    case Enum.filter(devices, &Device.match_id?(&1, id)) do
      [] ->
        DalaDev.Output.error("No device matched \"#{id}\".")
        DalaDev.Output.hint("Run `mix dala.devices` to see available device IDs.")
        []

      matched ->
        matched
    end
  end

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
