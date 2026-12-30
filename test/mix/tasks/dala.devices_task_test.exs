defmodule Mix.Tasks.Dala.DevicesTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.Device

  setup do
    previous_android = Process.get(:dala_devices_android_lister)
    previous_ios = Process.get(:dala_devices_ios_lister)

    on_exit(fn ->
      if previous_android,
        do: Process.put(:dala_devices_android_lister, previous_android),
        else: Process.delete(:dala_devices_android_lister)

      if previous_ios,
        do: Process.put(:dala_devices_ios_lister, previous_ios),
        else: Process.delete(:dala_devices_ios_lister)
    end)

    :ok
  end

  test "prints android and ios devices and hints" do
    Process.put(:dala_devices_android_lister, fn ->
      [
        %Device{
          serial: "emulator-5554",
          name: "Pixel",
          platform: :android,
          type: :emulator,
          status: :connected,
          version: "14"
        }
      ]
    end)

    Process.put(:dala_devices_ios_lister, fn ->
      [
        %Device{
          serial: "UDID-1",
          name: "iPhone 16",
          platform: :ios,
          type: :simulator,
          status: :booted,
          version: "18.0"
        }
      ]
    end)

    output = capture_io(fn -> Mix.Tasks.Dala.Devices.run([]) end)

    assert output =~ "Android"
    assert output =~ "iOS"
    assert output =~ "Pixel"
    assert output =~ "iPhone 16"
    assert output =~ "mix dala.deploy --device"
  end

  test "prints none when no devices found" do
    Process.put(:dala_devices_android_lister, fn -> [] end)
    Process.put(:dala_devices_ios_lister, fn -> [] end)

    output = capture_io(fn -> Mix.Tasks.Dala.Devices.run([]) end)

    assert output =~ "(none)"
    refute output =~ "Pass the ID"
  end

  test "prints bench hints for physical devices" do
    Process.put(:dala_devices_android_lister, fn ->
      [
        %Device{
          serial: "ABC123",
          name: "Phone",
          platform: :android,
          type: :physical,
          status: :connected
        }
      ]
    end)

    Process.put(:dala_devices_ios_lister, fn ->
      [
        %Device{
          serial: "UDID-P",
          name: "iPhone",
          platform: :ios,
          type: :physical,
          status: :connected,
          host_ip: "192.168.1.10"
        }
      ]
    end)

    output = capture_io(fn -> Mix.Tasks.Dala.Devices.run([]) end)

    assert output =~ "mix dala.battery_bench_android --no-build --device ABC123"
    assert output =~ "mix dala.battery_bench_ios --no-build --wifi-ip 192.168.1.10"
  end
end
