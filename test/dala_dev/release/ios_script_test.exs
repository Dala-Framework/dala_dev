defmodule DalaDev.Release.ScriptTest do
  use ExUnit.Case, async: true

  alias DalaDev.Release.Script

  test "release_device_sh includes required release build and signing anchors" do
    script = Script.release_device_sh()

    assert script =~ "#!/bin/bash"
    assert script =~ "ios/release_device.sh"
    assert script =~ "set -e"

    # Release-mode safety/identity markers
    assert script =~ "-DDALA_RELEASE"
    assert script =~ "no EPMD"
    refute script =~ "DALA_IOS_EPMD_BUILD_SRC"

    # Required signing/distribution inputs
    assert script =~
             "SIGN_IDENTITY=\"${DALA_IOS_SIGN_IDENTITY:?distribution signing identity not set}\""

    assert script =~ "PROFILE_UUID=\"${DALA_IOS_PROFILE_UUID:?App Store profile UUID not set}\""
    assert script =~ "codesign --force --sign \"$SIGN_IDENTITY\""
    assert script =~ "codesign --verify --deep --strict --verbose=2 \"$APP\""

    # IPA packaging
    assert script =~ "mkdir -p \"$IPA_STAGE/Payload\""
    assert script =~ "cp -r \"$APP\" \"$IPA_STAGE/Payload/\""
    assert script =~ "IPA_PATH=\"$OUTPUT_DIR/$APP_NAME.ipa\""
    assert script =~ "zip -qr \"$IPA_PATH\" Payload"
  end

  test "release_device_sh uses the Rust-based Dala launcher/NIF for device release builds" do
    script = Script.release_device_sh()

    assert script =~ "ios/rust"
    assert script =~ "native/dala_nif"
    assert script =~ "libdala_beam_ios.a"
    assert script =~ "libdala_nif.a"
    assert script =~ "-force_load"
    assert script =~ "aarch64-apple-ios"
    assert script =~ "--features dala_bundle_otp,dala_release"

    # No removed legacy launcher/NIF sources
    refute script =~ "dala_nif.m"
    refute script =~ "dala_beam.m"
    refute script =~ "driver_tab_ios.c"
  end

  test "release_device_sh includes Dala iOS bridge sources and frameworks" do
    script = Script.release_device_sh()

    assert script =~ "DalaCompat.m"
    assert script =~ "DalaBluetoothManager.m"
    assert script =~ "DalaCoreMLCInterface.m"
    assert script =~ "DalaMotionManager.m"
    assert script =~ "DalaNFCCInterface.m"

    assert script =~ "CoreBluetooth"
    assert script =~ "CoreML"
    assert script =~ "CoreMotion"
    assert script =~ "CoreNFC"
    assert script =~ "SystemConfiguration"
  end
end
