defmodule DalaDev.DeviceClipboardTest do
  use ExUnit.Case, async: true

  alias DalaDev.DeviceClipboard

  test "ios_get_command/1 builds pbpaste args" do
    assert DeviceClipboard.ios_get_command("UDID-1") == ["simctl", "pbpaste", "UDID-1"]
  end

  test "ios_put_command/2 builds pbcopy args" do
    assert DeviceClipboard.ios_put_command("UDID-1", "hello") == ["simctl", "pbcopy", "UDID-1"]
  end

  describe "get/2" do
    test "reads clipboard from selected iOS simulator" do
      devices = [
        %DalaDev.Device{serial: "SIM-1", platform: :ios, type: :simulator, status: :booted}
      ]

      exec = fn args, input ->
        assert args == ["simctl", "pbpaste", "SIM-1"]
        assert input == nil
        {"token-123\n", 0}
      end

      assert {:ok, "token-123\n"} = DeviceClipboard.get("SIM-1", devices: devices, exec: exec)
    end

    test "returns error when simctl pbpaste fails" do
      devices = [
        %DalaDev.Device{serial: "SIM-1", platform: :ios, type: :simulator, status: :booted}
      ]

      assert {:error, "simctl pbpaste failed"} =
               DeviceClipboard.get(nil, devices: devices, exec: fn _, _ -> {"boom", 1} end)
    end

    test "returns android error" do
      devices = [
        %DalaDev.Device{
          serial: "emulator-5554",
          platform: :android,
          type: :emulator,
          status: :connected
        }
      ]

      assert {:error, msg} =
               DeviceClipboard.get(nil, devices: devices, exec: fn _, _ -> flunk("no exec") end)

      assert msg =~ "adb cannot read the Android clipboard"
    end

    test "returns physical ios error" do
      devices = [
        %DalaDev.Device{serial: "UDID-P", platform: :ios, type: :physical, status: :connected}
      ]

      assert {:error, msg} = DeviceClipboard.get(nil, devices: devices)
      assert msg =~ "physical iOS clipboard"
    end

    test "returns error when no devices" do
      assert {:error, "no connected devices found"} = DeviceClipboard.get(nil, devices: [])
    end

    test "returns error when device id does not match" do
      devices = [
        %DalaDev.Device{serial: "SIM-1", platform: :ios, type: :simulator, status: :booted}
      ]

      assert {:error, "no device matched \"NOPE\""} =
               DeviceClipboard.get("NOPE", devices: devices)
    end
  end

  describe "put/3" do
    test "writes clipboard to selected iOS simulator" do
      devices = [
        %DalaDev.Device{serial: "SIM-1", platform: :ios, type: :simulator, status: :booted}
      ]

      exec = fn args, input ->
        assert args == ["simctl", "pbcopy", "SIM-1"]
        assert input == "hello"
        {"", 0}
      end

      assert {:ok, "clipboard set"} =
               DeviceClipboard.put("hello", "SIM-1", devices: devices, exec: exec)
    end

    test "returns error when simctl pbcopy fails" do
      devices = [
        %DalaDev.Device{serial: "SIM-1", platform: :ios, type: :simulator, status: :booted}
      ]

      assert {:error, "simctl pbcopy failed"} =
               DeviceClipboard.put("hello", nil, devices: devices, exec: fn _, _ -> {"", 2} end)
    end

    test "returns android error" do
      devices = [
        %DalaDev.Device{
          serial: "emulator-5554",
          platform: :android,
          type: :emulator,
          status: :connected
        }
      ]

      assert {:error, msg} = DeviceClipboard.put("x", nil, devices: devices)
      assert msg =~ "adb cannot set the Android clipboard"
    end

    test "returns physical ios error" do
      devices = [
        %DalaDev.Device{serial: "UDID-P", platform: :ios, type: :physical, status: :connected}
      ]

      assert {:error, msg} = DeviceClipboard.put("x", nil, devices: devices)
      assert msg =~ "physical iOS clipboard"
    end
  end
end
