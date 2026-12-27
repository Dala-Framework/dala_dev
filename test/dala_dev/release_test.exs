defmodule DalaDev.ReleaseTest do
  use ExUnit.Case, async: false

  alias DalaDev.Release

  defp base_cfg do
    [
      dala_dir: File.cwd!(),
      bundle_id: "com.example.app",
      ios_team_id: "TEAM123",
      ios_dist_sign_identity: "Apple Distribution: Example (TEAM123)",
      ios_dist_profile_uuid: "profile-uuid"
    ]
  end

  test "build_ipa/1 returns error when macOS check fails" do
    assert {:error, "not mac"} =
             Release.build_ipa(
               check_macos: fn -> {:error, "not mac"} end,
               check_xcrun: fn -> :ok end,
               load_config: fn -> base_cfg() end,
               ensure_otp: fn -> {:ok, "/tmp/otp"} end
             )
  end

  test "build_ipa/1 returns error when xcrun is missing" do
    assert {:error, "no xcrun"} =
             Release.build_ipa(
               check_macos: fn -> :ok end,
               check_xcrun: fn -> {:error, "no xcrun"} end,
               load_config: fn -> base_cfg() end,
               ensure_otp: fn -> {:ok, "/tmp/otp"} end
             )
  end

  test "build_ipa/1 returns error when OTP runtime is unavailable" do
    assert {:error, "no otp"} =
             Release.build_ipa(
               check_macos: fn -> :ok end,
               check_xcrun: fn -> :ok end,
               load_config: fn -> base_cfg() end,
               resolve_signing: fn cfg -> {:ok, cfg} end,
               ensure_otp: fn -> {:error, "no otp"} end
             )
  end

  test "build_ipa/1 builds script and returns ipa path on success" do
    dir = Path.join(System.tmp_dir!(), "dala_release_test_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    script_path = Path.join(dir, "release_device.sh")
    output_dir = Path.join(dir, "out")

    exec = fn cmd, args, opts ->
      send(self(), {:exec, cmd, args, opts})
      {"", 0}
    end

    assert {:ok, ipa_path} =
             Release.build_ipa(
               check_macos: fn -> :ok end,
               check_xcrun: fn -> :ok end,
               load_config: fn -> base_cfg() end,
               resolve_signing: fn cfg -> {:ok, cfg} end,
               ensure_otp: fn -> {:ok, "/tmp/otp-root"} end,
               exec: exec,
               output_dir: output_dir,
               script_path: script_path
             )

    assert File.exists?(script_path)
    assert File.read!(script_path) =~ "#!/bin/bash"
    assert String.ends_with?(ipa_path, ".ipa")
    assert Path.dirname(ipa_path) == output_dir

    assert_received {:exec, "bash", [^script_path], opts}
    env = Map.new(opts[:env])
    assert env["DALA_RELEASE_OUTPUT_DIR"] == output_dir
    assert env["DALA_IOS_DEVICE_OTP_ROOT"] == "/tmp/otp-root"
    assert env["DALA_IOS_BUNDLE_ID"] == "com.example.app"
  end

  test "build_ipa/1 returns error when release script fails" do
    dir = Path.join(System.tmp_dir!(), "dala_release_fail_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)

    assert {:error, "release_device.sh failed — check output above"} =
             Release.build_ipa(
               check_macos: fn -> :ok end,
               check_xcrun: fn -> :ok end,
               load_config: fn -> base_cfg() end,
               resolve_signing: fn cfg -> {:ok, cfg} end,
               ensure_otp: fn -> {:ok, "/tmp/otp-root"} end,
               exec: fn _, _, _ -> {"boom", 1} end,
               output_dir: Path.join(dir, "out"),
               script_path: Path.join(dir, "release_device.sh")
             )
  end
end
