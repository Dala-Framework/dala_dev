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

  describe "resolve_native_env/1" do
    test "explicit target wins over device auto-detection" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :android,
                 target: "android-emulator",
                 device: "ABC123",
                 android_devices: [
                   %DalaDev.Device{
                     platform: :android,
                     serial: "ABC123",
                     type: :physical,
                     status: :discovered
                   }
                 ],
                 host_arch: "aarch64"
               )

      assert env.env == "android-emulator"
      assert env.abis == ["arm64-v8a"]
      assert env.reason == :explicit_target
    end

    test "connected emulator selects emulator environment" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :android,
                 android_devices: [
                   %DalaDev.Device{
                     platform: :android,
                     serial: "emulator-5554",
                     type: :emulator,
                     status: :discovered
                   }
                 ],
                 host_arch: "aarch64"
               )

      assert env.env == "android-emulator"
      assert env.abis == ["arm64-v8a"]
    end

    test "android emulator defaults to host-compatible ABI on x86_64" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :android,
                 target: "android-emulator",
                 android_devices: [],
                 host_arch: "x86_64"
               )

      assert env.abis == ["x86_64"]
    end

    test "mixed connected device types require explicit selection" do
      devices = [
        %DalaDev.Device{
          platform: :android,
          serial: "emulator-5554",
          type: :emulator,
          status: :discovered
        },
        %DalaDev.Device{platform: :android, serial: "R58M", type: :physical, status: :discovered}
      ]

      assert {:error, msg} =
               Targets.resolve_native_env(
                 platform: :android,
                 android_devices: devices,
                 host_arch: "aarch64"
               )

      assert msg =~ "Ambiguous connected Android devices"
      assert msg =~ "emulator-5554"
      assert msg =~ "R58M"
      assert msg =~ "--target"
    end

    test "invalid target is rejected" do
      assert {:error, msg} =
               Targets.resolve_native_env(platform: :android, target: "android-potato")

      assert msg =~ "unknown --target"
      assert msg =~ "android-potato"
      assert msg =~ "android-emulator"
    end

    test "platform/target conflict is rejected" do
      assert {:error, msg} =
               Targets.resolve_native_env(platform: :android, target: "ios-simulator")

      assert msg =~ "conflicts"
    end

    test "nil host_arch falls back to detected host arch for android emulator" do
      # regression: explicit nil must not override host-arch detection (native_build passes nil)
      expected_abi =
        if Targets.host_arch() in ["aarch64", "arm64"], do: "arm64-v8a", else: "x86_64"

      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :android,
                 device: "emulator-5554",
                 android_devices: [],
                 host_arch: nil
               )

      assert env.env == "android-emulator"
      assert env.abis == [expected_abi]
    end

    test "ios simulator resolves host architecture on intel" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :ios,
                 target: "ios-simulator",
                 ios_devices: [],
                 host_arch: "x86_64"
               )

      assert env.env == "ios-simulator"
      assert env.arch == "x86_64"
      assert env.otp_targets == ["ios-sim"]

      assert env.script_env == [
               {"DALA_BUILD_ENV", "ios-simulator"},
               {"DALA_IOS_SIM_ARCH", "x86_64"}
             ]
    end

    test "ios simulator resolves host architecture on apple silicon" do
      assert {:ok, env} =
               Targets.resolve_native_env(platform: :ios, ios_devices: [], host_arch: "arm64")

      assert env.env == "ios-simulator"
      assert env.arch == "arm64"
    end

    test "ios device resolves to arm64 device env" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :ios,
                 target: "ios-device",
                 ios_devices: [],
                 host_arch: "arm64"
               )

      assert env.env == "ios-device"
      assert env.arch == "arm64"
      assert env.otp_targets == ["ios-device"]
      assert env.script_env == [{"DALA_BUILD_ENV", "ios-device"}]
    end

    test "android device default includes both ABIs" do
      assert {:ok, env} =
               Targets.resolve_native_env(
                 platform: :android,
                 android_devices: [],
                 host_arch: "arm64"
               )

      assert env.env == "android-device"
      assert env.abis == ["arm64-v8a", "armeabi-v7a"]

      assert env.gradle_env == [
               {"DALA_BUILD_ENV", "android-device"},
               {"DALA_ANDROID_ABIS", "arm64-v8a,armeabi-v7a"}
             ]
    end
  end
end
