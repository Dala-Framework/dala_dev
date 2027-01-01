defmodule DalaDev.Build.Ios.ScriptTest do
  use ExUnit.Case, async: true

  alias DalaDev.Build.Ios.Script

  test "build_device_sh/0 returns the generated shell script" do
    script = Script.build_device_sh()
    assert is_binary(script)
    assert script =~ "#!/bin/bash"
    assert script =~ "ios/build_device.sh"
    assert script =~ "DALA_IOS_DEVICE_OTP_ROOT"
    assert script =~ "DALA_APP_NAME"
    assert script =~ "crypto shim"
    assert script =~ "DALA_IOS_SKIP_INSTALL"
    assert script =~ "Skipping device install"
  end
end
