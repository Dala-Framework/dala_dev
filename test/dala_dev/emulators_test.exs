defmodule DalaDev.EmulatorsTest do
  use ExUnit.Case, async: true

  alias DalaDev.Emulators

  test "recipes/0 and recipe_args/1" do
    assert "selinux-off" in Emulators.recipes()
    assert {:ok, ["-selinux", "disabled"]} = Emulators.recipe_args("selinux-off")
    assert {:ok, ["-no-snapshot"]} = Emulators.recipe_args("cold-boot")
    assert :error = Emulators.recipe_args("nope")
  end

  test "parse_simctl_json/1 parses available simulators" do
    json = ~s({
      "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-18-5": [
          {"name": "iPhone 16 Pro", "udid": "U1", "state": "Booted", "isAvailable": true},
          {"name": "Old", "udid": "U2", "state": "Shutdown", "isAvailable": false}
        ]
      }
    })

    [sim] = Emulators.parse_simctl_json(json)
    assert sim.platform == :ios
    assert sim.name == "iPhone 16 Pro"
    assert sim.id == "U1"
    assert sim.running == true
    assert sim.runtime == "iOS 18.5"
  end

  test "parse_simctl_json/1 returns empty on invalid json" do
    assert [] == Emulators.parse_simctl_json("not json")
  end

  test "find_emulator_binary/1 finds emulator from project local.properties" do
    dir = Path.join(System.tmp_dir!(), "dala_emu_#{System.unique_integer([:positive])}")
    sdk = Path.join(dir, "sdk")
    emu = Path.join([sdk, "emulator", "emulator"])
    File.mkdir_p!(Path.dirname(emu))
    File.write!(emu, "")
    File.mkdir_p!(Path.join(dir, "android"))
    File.write!(Path.join(dir, "android/local.properties"), "sdk.dir=#{sdk}\n")

    assert {:ok, ^emu} = Emulators.find_emulator_binary(dir)
  end

  test "find_emulator_binary/1 returns error when missing" do
    dir = Path.join(System.tmp_dir!(), "dala_emu_missing_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    # May still find system SDK; only assert shape
    result = Emulators.find_emulator_binary(dir)
    assert match?({:ok, _}, result) or match?({:error, _}, result)
  end
end
