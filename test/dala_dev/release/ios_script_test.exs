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
end
