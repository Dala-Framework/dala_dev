defmodule DalaDev.PackageManifestTest do
  use ExUnit.Case, async: true

  test "package files include OTP release scripts without python cache artifacts" do
    files = Mix.Project.config()[:package][:files]

    assert is_list(files)
    assert "lib" in files
    assert "mix.exs" in files
    assert "README.md" in files

    for required <- [
          "scripts/release/_lib.sh",
          "scripts/release/check_android_16kb.py",
          "scripts/release/tarball_android_arm64.sh",
          "scripts/release/tarball_android_arm32.sh",
          "scripts/release/tarball_ios_sim.sh",
          "scripts/release/tarball_ios_device.sh",
          "scripts/release/xcompile_android.sh",
          "scripts/release/xcompile_android_arm32.sh",
          "scripts/release/xcompile_ios_device.sh",
          "scripts/release/patches/0002-ios-device-epmd-no-daemon.patch"
        ] do
      assert required in files, "expected package files to include #{required}"
    end

    refute Enum.any?(files, &String.contains?(&1, "__pycache__"))
    refute Enum.any?(files, &String.ends_with?(&1, ".pyc"))
  end
end
