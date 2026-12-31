defmodule DalaDev.Deploy.Ios do
  @moduledoc false

  alias DalaDev.Device
  alias DalaDev.Discovery.IOS

  defp app_name, do: Mix.Project.config()[:app] |> to_string()
  defp bundle_id, do: DalaDev.Config.bundle_id()
  defp ios_bundle_id, do: bundle_id()

  defp sys_cmd(cmd, args, opts) do
    runner = Process.get(:dala_ios_deploy_sys_cmd, &System.cmd/3)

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

  defp ios_beams_dir do
    Path.join([
      System.get_env("DALA_SIM_RUNTIME_DIR") || DalaDev.Paths.sim_runtime_dir(),
      "otp/#{app_name()}"
    ])
  end

  # ── iOS ─────────────────────────────────────────────────────────────────────

  @spec deploy(Device.t(), [String.t()], keyword()) ::
          {:ok, Device.t()} | {:error, term()}
  def deploy(%Device{type: :physical} = device, beam_dirs, opts) do
    deploy_ios_physical(device, beam_dirs, opts)
  end

  def deploy(device, beam_dirs, opts) do
    deploy_ios_simulator(device, beam_dirs, opts)
  end

  @spec deploy_ios_simulator(Device.t(), [String.t()], keyword()) ::
          {:ok, Device.t()} | {:error, term()}
  def deploy_ios_simulator(%Device{serial: udid} = device, beam_dirs, opts) do
    restart = Keyword.get(opts, :restart, true)
    dist_port = Keyword.get(opts, :dist_port, 9100)
    beam_flags = Keyword.get(opts, :beam_flags, nil)

    try do
      File.mkdir_p!(ios_beams_dir())

      # Use rsync rather than cp -r for two reasons that hit Nix users hard:
      #
      # 1. macOS BSD `cp` preserves source mode in practice (despite what the
      #    man page implies). Sources in /nix/store are mode 444, so cp leaves
      #    444 files in our managed runtime dir; the next deploy then trips on
      #    `cp: cannot create regular file ... Permission denied` when trying
      #    to overwrite them.
      #
      # 2. cp -r unconditionally overwrites every file, even when nothing has
      #    changed. rsync's mtime+size check skips identical files, so a
      #    no-op deploy after a previous successful one is genuinely a no-op.
      #
      # `--no-perms` keeps existing destination permissions untouched and uses
      # the user's umask for newly-created files (so we don't propagate Nix's
      # 444 mode). rsync's atomic-rename writer can also overwrite a 444
      # destination cleanly without needing a chmod first.
      Enum.each(beam_dirs, fn dir ->
        abs_dir = Path.expand(dir)

        case sys_cmd(
               "rsync",
               ["-a", "--no-perms", "#{abs_dir}/", "#{ios_beams_dir()}/"],
               stderr_to_stdout: true
             ) do
          {_, 0} -> :ok
          {out, _} -> throw({:error, "rsync failed: #{out}"})
        end
      end)

      # Push priv/ alongside the BEAMs so migrations and other priv assets are
      # available at runtime. On iOS, beams_dir = $RUNTIME_DIR/APP_NAME and
      # DALA_DATA_DIR = the app's Documents directory — these are two different
      # paths, so we can't derive beams_dir from DALA_DATA_DIR. dala_beam.m sets
      # DALA_BEAMS_DIR=beams_dir explicitly so app code always knows where to look.
      local_priv = Path.join(File.cwd!(), "priv")

      if File.dir?(local_priv) do
        priv_dest = Path.join(ios_beams_dir(), "priv")
        File.mkdir_p!(priv_dest)

        case sys_cmd(
               "rsync",
               ["-a", "--no-perms", "#{Path.expand(local_priv)}/", "#{priv_dest}/"],
               stderr_to_stdout: true
             ) do
          {_, 0} -> :ok
          {out, _} -> DalaDev.Output.warn("    (warning: iOS priv push failed: #{out})")
        end
      end

      if beam_flags do
        File.write!(Path.join(ios_beams_dir(), "dala_beam_flags"), beam_flags)
      end

      if restart do
        IOS.terminate_app(udid, ios_bundle_id())
        :timer.sleep(300)
        IOS.launch_app(udid, ios_bundle_id(), dist_port: dist_port)
      end

      {:ok, device}
    catch
      {:error, reason} -> {:error, reason}
    end
  end

  # Physical iOS deploy: push BEAMs into the app's Documents container via
  # `xcrun devicectl`. dala_beam.m (DALA_BUNDLE_OTP build) checks
  # Documents/otp/<app>/ at startup and prefers it over the read-only in-bundle
  # copy, enabling fast deploys without a full Xcode rebuild.
  #
  # The merged staging dir is named <app> so that devicectl's directory-copy
  # semantics land the files at Documents/otp/<app>/ on device.
  @spec deploy_ios_physical(Device.t(), [String.t()], keyword()) ::
          {:ok, Device.t()} | {:error, term()}
  def deploy_ios_physical(%Device{serial: udid} = device, beam_dirs, opts) do
    restart = Keyword.get(opts, :restart, true)
    beam_flags = Keyword.get(opts, :beam_flags, nil)
    bundle = ios_bundle_id()
    app = app_name()

    # When discovered via WiFi-only EPMD scan the serial is the IP address, which
    # xcrun devicectl does not accept as a --device argument. Resolve to a hardware
    # UDID before proceeding.
    udid = resolve_ios_udid_if_ip(udid)

    if Regex.match?(Regex.compile!("^\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}$"), udid) do
      throw(
        {:error,
         "device only reachable via WiFi (#{udid}) — use `mix dala.push` for BEAM-only updates, or connect via USB for a native deploy"}
      )
    end

    # Stage all BEAMs (and priv/) into a temp dir named <app>.
    staging_parent =
      Path.join(System.tmp_dir!(), "dala_ios_deploy_#{:erlang.unique_integer([:positive])}")

    staging_dir = Path.join(staging_parent, app)
    File.mkdir_p!(staging_dir)

    try do
      Enum.each(beam_dirs, fn dir ->
        case sys_cmd("cp", ["-r", "#{Path.expand(dir)}/.", staging_dir], stderr_to_stdout: true) do
          {_, 0} -> :ok
          {out, _} -> throw({:error, "cp failed: #{out}"})
        end
      end)

      local_priv = Path.join(File.cwd!(), "priv")

      if File.dir?(local_priv) do
        priv_dest = Path.join(staging_dir, "priv")
        File.mkdir_p!(priv_dest)

        case sys_cmd("cp", ["-r", "#{Path.expand(local_priv)}/.", priv_dest],
               stderr_to_stdout: true
             ) do
          {_, 0} -> :ok
          {out, _} -> DalaDev.Output.warn("    (warning: priv copy failed: #{out})")
        end
      end

      if beam_flags do
        File.write!(Path.join(staging_dir, "dala_beam_flags"), beam_flags)
      end

      # devicectl copies the contents of --source into --destination.
      # To land BEAMs at Documents/otp/<app>/, the destination must include
      # the app subdirectory explicitly (staging_dir naming alone is not enough).
      case sys_cmd(
             "xcrun",
             [
               "devicectl",
               "device",
               "copy",
               "to",
               "--device",
               udid,
               "--domain-type",
               "appDataContainer",
               "--domain-identifier",
               bundle,
               "--source",
               staging_dir,
               "--destination",
               "Documents/otp/#{app}"
             ],
             stderr_to_stdout: true
           ) do
        {_, 0} ->
          :ok

        {out, _} ->
          reason =
            if String.contains?(out, "ContainerLookupErrorDomain") do
              """
              App '#{bundle}' is not installed on this device.

              To fix this, you need to build and install the app on the device first.
              The easiest way is to open the ios/ directory in Xcode and run on device:

                  open ios/*.xcodeproj    (or ios/*.xcworkspace)

              Then select your device in Xcode and press Run (⌘R).

              Alternatively, if you have another app with a different bundle ID already
              installed on the device, update bundle_id in dala.exs to match it:

                  config :dala_dev, bundle_id: "com.yourcompany.yourapp"
              """
            else
              "devicectl copy failed: #{out}"
            end

          throw({:error, reason})
      end

      if restart, do: IOS.restart_app_physical(udid, bundle)

      {:ok, device}
    catch
      {:error, reason} -> {:error, reason}
    after
      File.rm_rf!(staging_parent)
    end
  end

  # ── iOS WiFi UDID resolution ──────────────────────────────────────────────────

  # When a physical device was discovered only via LAN EPMD scan (no USB), its
  # serial is the IP address. xcrun devicectl requires a hardware UDID or
  # CoreDevice UUID for --device. This function resolves an IP to a UDID.
  defp resolve_ios_udid_if_ip(udid) do
    if Regex.match?(Regex.compile!("^\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}$"), udid) do
      resolve_udid_from_ip(udid) || udid
    else
      udid
    end
  end

  defp resolve_udid_from_ip(ip) do
    # Strategy 1: idevice_id -n lists network-connected device UDIDs.
    # If exactly one is found, it must be the WiFi-only device we're targeting.
    # Strategy 2: xcrun devicectl list devices, subtract known USB devices.
    from_idevice_id_network(ip) ||
      from_devicectl_list(ip)
  end

  defp from_idevice_id_network(ip) do
    with true <- not is_nil(System.find_executable("idevice_id")),
         {out, 0} <- sys_cmd("idevice_id", ["-n"], stderr_to_stdout: true),
         udids <-
           out |> String.split("\n") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "")),
         true <- udids != [] do
      # With a single network device, return it immediately without querying its IP.
      # With multiple, use ideviceinfo to find which UDID has the target IP.
      case udids do
        [single] ->
          single

        many ->
          Enum.find_value(many, fn udid ->
            case sys_cmd("ideviceinfo", ["--network", "-u", udid, "-k", "IPAddress"],
                   stderr_to_stdout: true
                 ) do
              {ip_out, 0} ->
                if String.trim(ip_out) == ip, do: udid, else: nil

              _ ->
                nil
            end
          end)
      end
    else
      _ -> nil
    end
  end

  defp from_devicectl_list(_ip) do
    usb_udids =
      if System.find_executable("idevice_id") do
        case sys_cmd("idevice_id", ["-l"], stderr_to_stdout: true) do
          {out, 0} ->
            out
            |> String.split("\n")
            |> Enum.map(&String.trim/1)
            |> Enum.reject(&(&1 == ""))
            |> MapSet.new()

          _ ->
            MapSet.new()
        end
      else
        MapSet.new()
      end

    with {json, 0} <-
           sys_cmd("xcrun", ["devicectl", "list", "devices", "--json-output", "-"],
             stderr_to_stdout: true
           ),
         {:ok, data} <- JSON.decode(json),
         devices <- get_in(data, ["result", "devices"]) || [],
         wifi_only <-
           Enum.reject(devices, fn d ->
             hw_udid = get_in(d, ["hardwareProperties", "udid"]) || ""
             MapSet.member?(usb_udids, hw_udid)
           end),
         [device] <- wifi_only,
         udid when not is_nil(udid) <- get_in(device, ["hardwareProperties", "udid"]) do
      udid
    else
      _ -> nil
    end
  end
end
