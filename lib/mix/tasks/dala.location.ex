defmodule Mix.Tasks.Dala.Location do
  use Mix.Task

  @shortdoc "Spoof the device location (emulator / simulator)"

  @moduledoc """
  Pins a device's location for testing `Dala.Platform.Location` without
  moving.

      mix dala.location set 21.0278,105.8342
      mix dala.location set 37.7749,-122.4194 --device 5554
      mix dala.location reset                     # stop spoofing (iOS Simulator)

  Supported on Android **emulators** (`adb emu geo fix`) and iOS Simulators
  (`xcrun simctl location`). Physical devices need platform tooling — a mock
  location app on Android, Xcode's Features → Location on iOS.
  """

  @switches [device: :string, quiet: :boolean, json: :boolean]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, positional, _} = DalaDev.CLI.parse(args, switches: @switches)

      DalaDev.CLI.configure_output(opts)

      hooks = Application.get_env(:dala_dev, :location_task_hooks, %{})
      set_fn = Map.get(hooks, :set, &DalaDev.LocationSpoof.set/3)
      clear = Map.get(hooks, :clear, &DalaDev.LocationSpoof.clear/1)

      case positional do
        ["set", coords] ->
          case DalaDev.LocationSpoof.parse_coords(coords) do
            {:ok, lat, lng} ->
              handle_result(set_fn.(lat, lng, opts[:device]))

            {:error, reason} ->
              DalaDev.Output.error(reason)
          end

        ["reset"] ->
          handle_result(clear.(opts[:device]))

        _ ->
          Mix.raise("Usage: mix dala.location <set <lat>,<lng> | reset> [--device <id>]")
      end
    end
  end

  defp handle_result({:ok, msg}), do: DalaDev.Output.success(msg)

  defp handle_result({:error, reason}) do
    DalaDev.Output.error(reason)
    DalaDev.Output.hint("Run `mix dala.devices` to check what kind of device is connected")
  end
end
