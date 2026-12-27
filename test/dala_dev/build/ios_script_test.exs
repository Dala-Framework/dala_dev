defmodule DalaDev.Build.Ios.ScriptTest do
  use ExUnit.Case, async: true

  alias DalaDev.Build.Ios.Script

  test "build_device_sh includes required device build anchors" do
    script = Script.build_device_sh()

    assert script =~ "#!/bin/bash"
    assert script =~ "ios/build_device.sh"
    assert script =~ "DEVICE_UDID=\"${1:?Usage: build_device.sh <device-udid>}\""
    assert script =~ "APP_NAME=\"${DALA_APP_NAME:?DALA_APP_NAME not set}\""
    assert script =~ "DALA_IOS_EPMD_BUILD_SRC"
    assert script =~ "xcrun devicectl device install app --device \"$DEVICE_UDID\" \"$APP\""
    assert script =~ "codesign --force --sign \"$SIGN_IDENTITY\""
  end
end
