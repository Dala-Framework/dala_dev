defmodule DalaDev.Discovery.IOS.ParsingTest do
  use ExUnit.Case, async: true

  alias DalaDev.Discovery.IOS.Parsing

  test "parse_runtime_version/1 parses iOS runtime id" do
    assert Parsing.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.iOS-18-5") ==
             "iOS 18.5"
  end

  test "parse_runtime_version/1 falls back to last segment" do
    assert Parsing.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.tvOS-18-0") ==
             "tvOS.18.0"
  end

  test "parse_simctl_json/1 returns booted simulators only" do
    json = ~s({
      "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-18-5": [
          {"udid": "AAA-BBB", "name": "iPhone 16 Pro", "state": "Booted"},
          {"udid": "CCC-DDD", "name": "iPhone SE", "state": "Shutdown"}
        ]
      }
    })

    [device] = Parsing.parse_simctl_json(json)
    assert device.serial == "AAA-BBB"
    assert device.name == "iPhone 16 Pro"
    assert device.version == "iOS 18.5"
    assert device.platform == :ios
    assert device.type == :simulator
    assert device.status == :booted
    assert is_atom(device.node)
    assert Atom.to_string(device.node) =~ "aaabbb"
  end

  test "parse_simctl_text/1 parses booted lines" do
    output = """
    -- iOS 18.5 --
        iPhone 16 Pro (AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE) (Booted)
        iPhone SE (11111111-2222-3333-4444-555555555555) (Shutdown)
    """

    [device] = Parsing.parse_simctl_text(output)
    assert device.serial == "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    assert device.name == "iPhone 16 Pro"
    assert device.status == :booted
  end

  test "parse_simctl_text/1 ignores non-booted lines" do
    assert [] == Parsing.parse_simctl_text("nothing here")
  end
end
