defmodule DalaDev.Server.DevicePollerTest do
  use ExUnit.Case, async: false

  alias DalaDev.Server.DevicePoller

  setup do
    prev = %{
      cmd: Application.get_env(:dala_dev, :device_poller_cmd),
      android: Application.get_env(:dala_dev, :device_poller_android_lister),
      ios: Application.get_env(:dala_dev, :device_poller_ios_lister),
      macos: Application.get_env(:dala_dev, :device_poller_macos?)
    }

    on_exit(fn ->
      Enum.each(prev, fn
        {key, nil} -> Application.delete_env(:dala_dev, :"device_poller_#{key}")
        {:cmd, v} -> Application.put_env(:dala_dev, :device_poller_cmd, v)
        {:android, v} -> Application.put_env(:dala_dev, :device_poller_android_lister, v)
        {:ios, v} -> Application.put_env(:dala_dev, :device_poller_ios_lister, v)
        {:macos, v} -> Application.put_env(:dala_dev, :device_poller_macos?, v)
      end)
    end)

    :ok
  end

  test "init polls devices and handle_call returns them" do
    Application.put_env(:dala_dev, :device_poller_android_lister, fn ->
      [%{serial: "A1", status: :connected}, %{serial: "A2", status: :unauthorized}]
    end)

    Application.put_env(:dala_dev, :device_poller_ios_lister, fn ->
      [%{serial: "I1", status: :booted}, %{serial: "I2", status: :shutdown}]
    end)

    Application.put_env(:dala_dev, :device_poller_macos?, fn -> true end)

    Application.put_env(:dala_dev, :device_poller_cmd, fn
      "adb", ["-s", "A1", "shell", "dumpsys battery"], _ ->
        {"level: 55\n", 0}

      "adb", ["-s", "A1", "shell", "pidof $(pm list packages -3 | head -1 | cut -d: -f2)"], _ ->
        {"999\n", 0}
    end)

    {:ok, state} = DevicePoller.init([])

    assert [
             %{serial: "A1", battery: 55, beam_running: true},
             %{serial: "I1", battery: nil, beam_running: nil}
           ] = state.devices

    assert {:reply, devices, ^state} =
             DevicePoller.handle_call(:get_devices, {self(), make_ref()}, state)

    assert length(devices) == 2
  end

  test "handle_info :poll broadcasts when devices change" do
    case start_supervised({Phoenix.PubSub, name: DalaDev.PubSub}) do
      {:ok, _} -> :ok
      {:error, {:already_started, _}} -> :ok
    end

    Application.put_env(:dala_dev, :device_poller_android_lister, fn -> [] end)
    Application.put_env(:dala_dev, :device_poller_ios_lister, fn -> [] end)
    Application.put_env(:dala_dev, :device_poller_macos?, fn -> false end)

    Phoenix.PubSub.subscribe(DalaDev.PubSub, "devices")

    state = %{devices: [%{serial: "old"}]}
    {:noreply, new_state} = DevicePoller.handle_info(:poll, state)
    assert new_state.devices == []
    assert_receive {:devices_updated, []}
  end
end
