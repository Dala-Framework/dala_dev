defmodule DalaDev.ReleaseScriptsAndroidEnvTest do
  use ExUnit.Case, async: true

  @arm64 "scripts/release/xcompile_android.sh"
  @arm32 "scripts/release/xcompile_android_arm32.sh"

  test "android xcompile scripts configure NDK toolchain PATH and default API level without overriding user value" do
    arm64 = File.read!(@arm64)
    arm32 = File.read!(@arm32)

    for script <- [arm64, arm32] do
      assert script =~ ~s(NDK_BIN="$ANDROID_NDK/toolchains/llvm/prebuilt/$NDK_HOST_TAG/bin")
      assert script =~ ~s(export PATH="$NDK_BIN:$PATH")
      assert script =~ "Android NDK LLVM toolchain bin not found at $NDK_BIN"
      # Default only when unset (must not override user-provided NDK_ABI_PLAT).
      assert script =~ ~r/:\s+"\$\{NDK_ABI_PLAT:=/
      assert script =~ "export NDK_ABI_PLAT"
    end

    assert arm64 =~ ~s(: "${NDK_ABI_PLAT:=android21}")
    assert arm32 =~ ~s(: "${NDK_ABI_PLAT:=androideabi21}")
  end

  test "android xcompile scripts keep NDK env setup before otp_build configure" do
    for path <- [@arm64, @arm32] do
      lines = File.read!(path) |> String.split("\n")
      env_idx = Enum.find_index(lines, &String.contains?(&1, "NDK_ABI_PLAT:="))
      configure_idx = Enum.find_index(lines, &String.contains?(&1, "./otp_build configure"))

      assert is_integer(env_idx)
      assert is_integer(configure_idx)
      assert env_idx < configure_idx, "#{path} must export NDK env before configure"
    end
  end
end
