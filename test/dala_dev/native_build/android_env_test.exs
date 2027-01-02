defmodule DalaDev.NativeBuild.AndroidEnvTest do
  use ExUnit.Case, async: true

  alias DalaDev.NativeBuild

  test "otp_dir_for_abi/2 resolves selected ABI dirs including x86_64" do
    dirs = %{"arm64-v8a" => "/tmp/arm64", "x86_64" => "/tmp/x86_64"}
    assert {:ok, "/tmp/x86_64"} = NativeBuild.otp_dir_for_abi("x86_64", dirs)
    assert {:ok, "/tmp/arm64"} = NativeBuild.otp_dir_for_abi("arm64-v8a", dirs)
  end

  test "otp_dir_for_abi/2 returns actionable error when ABI runtime not selected" do
    dirs = %{"arm64-v8a" => "/tmp/arm64"}
    assert {:error, msg} = NativeBuild.otp_dir_for_abi("x86_64", dirs)
    assert msg =~ "No OTP runtime was provisioned"
    assert msg =~ "x86_64"
    assert msg =~ "arm64-v8a"
  end

  test "legacy otp_dir_for_abi/3 remains compatible" do
    assert "/tmp/arm32" == NativeBuild.otp_dir_for_abi("armeabi-v7a", "/tmp/arm64", "/tmp/arm32")
    assert "/tmp/arm64" == NativeBuild.otp_dir_for_abi("arm64-v8a", "/tmp/arm64", "/tmp/arm32")
  end
end
