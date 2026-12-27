defmodule DalaDev.Build.TargetsTest do
  use ExUnit.Case, async: true

  alias DalaDev.Build.Targets

  test "ios_build_targets returns empty when toolchain missing" do
    assert Targets.ios_build_targets(%{
             toolchain: false,
             sim_script: true,
             physical_udid: nil,
             all_devices: false
           }) == []
  end

  test "filter_serials filters by id/port" do
    assert Targets.filter_serials(["abc:5555", "def"], "abc") == ["abc:5555"]
  end

  test "narrow_platforms_for_device/3 uses lister" do
    devices = [
      %DalaDev.Device{platform: :ios, serial: "SIM-1", type: :simulator, status: :booted}
    ]

    assert Targets.narrow_platforms_for_device([:android, :ios], "SIM-1", fn -> devices end) == [
             :ios
           ]
  end
end
