defmodule DalaDev.Build.Ios.ScriptTest do
  use ExUnit.Case, async: true

  alias DalaDev.Build.Ios.Script

  test "build_device_sh/0 returns the generated shell script" do
    script = Script.build_device_sh()
    assert script =~ "#!/bin/bash"
    assert script =~ "ios/build_device.sh"
    assert script =~ "DALA_IOS_DEVICE_OTP_ROOT"
    assert script =~ "DALA_APP_NAME"
    assert script =~ "crypto shim"
    assert script =~ "DALA_IOS_SKIP_INSTALL"
    assert script =~ "Skipping device install"
  end

  test "build_device_sh/0 uses the Rust-based Dala launcher/NIF for device builds" do
    script = Script.build_device_sh()

    assert script =~ "ios/rust"
    assert script =~ "native/dala_nif"
    assert script =~ "libdala_beam_ios.a"
    assert script =~ "libdala_nif.a"
    assert script =~ "-force_load"
    assert script =~ "aarch64-apple-ios"
    assert script =~ "--features dala_bundle_otp"

    # No removed legacy launcher/NIF sources
    refute script =~ "dala_nif.m"
    refute script =~ "dala_beam.m"
    refute script =~ "driver_tab_ios.c"
  end

  test "build_device_sh/0 includes Dala iOS bridge sources and frameworks" do
    script = Script.build_device_sh()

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

  test "build_device_sh/0 validates ios-device env and uses target-aware rust build" do
    script = Script.build_device_sh()
    assert script =~ "DALA_BUILD_ENV=\"${DALA_BUILD_ENV:-ios-device}\""
    assert script =~ "supports only ios-device target"
    assert script =~ "scripts/build_ios_rust.sh"
    assert script =~ "DALA_BUILD_ENV=ios-device bash scripts/build_ios_rust.sh"

    # preserve install/signing/epmd behavior
    assert script =~ "DALA_IOS_SKIP_INSTALL"
    assert script =~ "codesign"
    assert script =~ "xcrun devicectl"
    assert script =~ "epmd.c"

    # bash syntax check
    path =
      Path.join(System.tmp_dir!(), "dala_build_device_#{System.unique_integer([:positive])}.sh")

    File.write!(path, script)
    on_exit(fn -> File.rm(path) end)
    assert {_, 0} = System.cmd("bash", ["-n", path], stderr_to_stdout: true)
  end
end
