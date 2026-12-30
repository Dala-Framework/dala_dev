defmodule DalaDev.Discovery.IOS.DevicesTest do
  use ExUnit.Case, async: false

  alias DalaDev.Discovery.IOS.Devices

  setup do
    on_exit(fn ->
      Process.delete(:dala_ios_devices_cmd)
      Process.delete(:dala_ios_devices_find_exe)
    end)

    :ok
  end

  test "list_simulators returns [] when xcrun missing" do
    Process.put(:dala_ios_devices_find_exe, fn _ -> nil end)
    assert [] == Devices.list_simulators()
  end

  test "list_simulators parses booted simulators from json" do
    Process.put(:dala_ios_devices_find_exe, fn "xcrun" -> "/usr/bin/xcrun" end)

    json =
      Jason.encode!(%{
        "devices" => %{
          "com.apple.CoreSimulator.SimRuntime.iOS-18-0" => [
            %{"name" => "iPhone 16", "udid" => "UDID-1", "state" => "Booted"},
            %{"name" => "iPhone 15", "udid" => "UDID-2", "state" => "Shutdown"}
          ]
        }
      })

    Process.put(:dala_ios_devices_cmd, fn "xcrun", args, _opts ->
      if Enum.member?(args, "--json"), do: {json, 0}, else: {"", 1}
    end)

    sims = Devices.list_simulators()
    assert [%DalaDev.Device{platform: :ios, serial: "UDID-1", name: "iPhone 16"}] = sims
  end

  test "devicectl_ipv4_addresses returns [] when xcrun missing" do
    Process.put(:dala_ios_devices_find_exe, fn _ -> nil end)
    assert [] == Devices.devicectl_ipv4_addresses()
  end

  test "devicectl_ipv4_addresses parses json output" do
    Process.put(:dala_ios_devices_find_exe, fn _ -> "/usr/bin/xcrun" end)

    Process.put(:dala_ios_devices_cmd, fn "xcrun", args, _opts ->
      tmp = Enum.at(args, 4)

      json =
        Jason.encode!(%{
          "result" => %{
            "devices" => [
              %{
                "connectionProperties" => %{
                  "tunnelIPAddress" => "192.168.1.20",
                  "localHostnames" => []
                }
              }
            ]
          }
        })

      File.write!(tmp, json)
      {"", 0}
    end)

    assert ["192.168.1.20"] == Devices.devicectl_ipv4_addresses()
  end

  test "list_physical returns [] when no discovery sources" do
    Process.put(:dala_ios_devices_find_exe, fn _ -> nil end)
    Process.put(:dala_ios_devices_cmd, fn _cmd, _args, _opts -> {"", 1} end)
    assert [] == Devices.list_physical()
  end

  test "list_simulators falls back to text when json fails" do
    Process.put(:dala_ios_devices_find_exe, fn _ -> "/usr/bin/xcrun" end)
    call = :counters.new(1, [])

    Process.put(:dala_ios_devices_cmd, fn "xcrun", _args, _opts ->
      n = :counters.get(call, 1)
      :counters.add(call, 1, 1)
      if n == 0, do: raise("json unavailable"), else: {"iPhone 16 (UDID-T) (Booted)\n", 0}
    end)

    sims = Devices.list_simulators()
    assert is_list(sims)
  end

  test "list_physical parses USB device from ideviceinfo" do
    Process.put(:dala_ios_devices_find_exe, fn
      "ideviceinfo" -> "/usr/bin/ideviceinfo"
      _ -> nil
    end)

    Process.put(:dala_ios_devices_cmd, fn
      "arp", ["-a"], _opts ->
        {"", 0}

      "ideviceinfo", ["-k", "UniqueDeviceID"], _opts ->
        {"HW-UDID-1\n", 0}

      "ideviceinfo", ["-k", "DeviceName"], _opts ->
        {"Test iPhone\n", 0}

      "ideviceinfo", ["-k", "ProductVersion"], _opts ->
        {"18.1\n", 0}

      _cmd, _args, _opts ->
        {"", 1}
    end)

    devices = Devices.list_physical()

    assert [
             %DalaDev.Device{
               platform: :ios,
               type: :physical,
               serial: "HW-UDID-1",
               name: "Test iPhone"
             }
           ] = devices
  end

  test "list_devices combines simulators and physical" do
    Process.put(:dala_ios_devices_find_exe, fn n ->
      if n == "xcrun", do: "/usr/bin/xcrun", else: nil
    end)

    json =
      Jason.encode!(%{
        "devices" => %{
          "com.apple.CoreSimulator.SimRuntime.iOS-18-0" => [
            %{"name" => "iPhone 16", "udid" => "UDID-1", "state" => "Booted"}
          ]
        }
      })

    Process.put(:dala_ios_devices_cmd, fn
      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts -> {json, 0}
      "arp", ["-a"], _opts -> {"", 0}
      _cmd, _args, _opts -> {"", 1}
    end)

    devices = Devices.list_devices()
    assert Enum.any?(devices, &(&1.serial == "UDID-1"))
  end
end
