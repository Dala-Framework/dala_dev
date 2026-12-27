defmodule DalaDev.Discovery.IOS do
  @moduledoc """
  Discovers iOS simulators via xcrun simctl.

  Physical iOS device support requires libimobiledevice (ideviceinfo, iproxy).
  Best-effort: works if tools are installed, degrades gracefully if not.
  """

  alias DalaDev.Device

  @doc "Returns booted iOS simulators and connected physical devices."
  @spec list_devices() :: [Device.t()]
  defdelegate list_devices(), to: DalaDev.Discovery.IOS.Devices

  @doc "Returns booted iOS simulators."
  @spec list_simulators() :: [Device.t()]
  defdelegate list_simulators(), to: DalaDev.Discovery.IOS.Devices

  @doc """
  Returns connected physical iOS devices.

  Always runs both USB discovery (`ideviceinfo`) and a LAN EPMD scan in
  parallel. The LAN scan finds the device's actual node IP (which is
  WiFi-first since dala_beam.m prefers a stable LAN address). The USB scan
  provides the UDID and device name. Results are merged: one device with the
  correct WiFi IP and full USB metadata.

  If only one path finds the device, that result is used directly — so this
  works on USB-only setups and WiFi-only setups equally. When USB finds a
  device but LAN scan doesn't (cold ARP, rapid app launch, etc.), the
  result is enriched via `xcrun devicectl` — we ask for the device's known
  hostnames + tunnel IPs, resolve to IPv4, and probe each with EPMD. Single
  TCP probe per candidate, so it costs ~50 ms in the success case and
  doesn't slow down the no-iOS path.
  """
  @spec list_physical() :: [Device.t()]
  defdelegate list_physical(), to: DalaDev.Discovery.IOS.Devices

  @doc """
  Returns the IPv4 addresses every connected physical device is known to
  reach Mac at, derived from `xcrun devicectl list devices --json-output`.
  """
  @spec devicectl_ipv4_addresses() :: [String.t()]
  defdelegate devicectl_ipv4_addresses(), to: DalaDev.Discovery.IOS.Devices

  @doc "Finds a physical iOS device at a given LAN IP (best-effort)."
  @spec find_physical_at(String.t()) :: Device.t() | nil
  defdelegate find_physical_at(ip), to: DalaDev.Discovery.IOS.Devices

  @doc """
  Parses the JSON output of `xcrun simctl list devices booted --json`.
  Exposed for testing.
  """
  @spec parse_simctl_json(String.t()) :: [Device.t()]
  defdelegate parse_simctl_json(json_string), to: DalaDev.Discovery.IOS.Parsing

  @doc """
  Parses the plain-text output of `xcrun simctl list devices booted`.
  Exposed for testing.
  """
  @spec parse_simctl_text(String.t()) :: [Device.t()]
  defdelegate parse_simctl_text(output), to: DalaDev.Discovery.IOS.Parsing

  @doc "Parses a CoreSimulator runtime key into a human-readable version string. Exposed for testing."
  @spec parse_runtime_version(String.t()) :: String.t()
  defdelegate parse_runtime_version(runtime), to: DalaDev.Discovery.IOS.Parsing

  @doc """
  Launches the app on a booted simulator.

  Passes two env vars through to the simulator app via `simctl`'s
  `SIMCTL_CHILD_*` mechanism (the prefix is stripped before delivery):

    * `DALA_DIST_PORT`        — Erlang dist listen port
    * `DALA_SIM_RUNTIME_DIR`  — directory the OTP runtime was written to,
      so `dala_beam.m` reads from the same place `ios/build.sh` wrote.
      Resolved by `DalaDev.Paths.sim_runtime_dir/1`.
  """
  @spec launch_app(String.t(), String.t(), keyword()) :: {String.t(), non_neg_integer()}
  def launch_app(udid, bundle_id, opts \\ []),
    do: DalaDev.Discovery.IOS.Control.launch_app(udid, bundle_id, opts)

  @spec terminate_app(String.t(), String.t()) :: {String.t(), non_neg_integer()}
  def terminate_app(udid, bundle_id),
    do: DalaDev.Discovery.IOS.Control.terminate_app(udid, bundle_id)

  @doc """
  Restarts the app on a physical iOS device via xcrun devicectl.
  Kills any other user-installed app first (they all share EPMD port 4369 and
  only one can run at a time), then launches the target app fresh.
  """
  @spec restart_app_physical(String.t(), String.t()) :: {String.t(), non_neg_integer()}
  def restart_app_physical(udid, bundle_id),
    do: DalaDev.Discovery.IOS.Control.restart_app_physical(udid, bundle_id)

  @doc """
  Enables the iOS accessibility system for the given simulator (or "booted").

  SwiftUI lazily populates its accessibility tree only when an accessibility
  service is active. `pegleg_nif:ui_tree/0` requires this to be called once
  per simulator session before it can return elements. Writes the VoiceOver
  preference into the simulator's preference store and posts the Darwin
  notification that UIKit listens to.

  Safe to call repeatedly — idempotent.
  """
  @spec enable_accessibility(String.t()) :: :ok
  def enable_accessibility(udid), do: DalaDev.Discovery.IOS.Control.enable_accessibility(udid)
end
