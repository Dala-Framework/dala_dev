defmodule DalaDev.Release.IosTest do
  use ExUnit.Case, async: true

  alias DalaDev.Release.Ios

  test "build_ipa/1 orchestrates release build with injected seams" do
    dir = Path.join(System.tmp_dir!(), "dala_release_ios_#{System.unique_integer([:positive])}")
    script_path = Path.join(dir, "release_device.sh")
    output_dir = Path.join(dir, "out")

    cfg = [
      dala_dir: "/tmp/dala",
      elixir_lib: System.tmp_dir!(),
      bundle_id: "com.example.app",
      ios_team_id: "TEAM",
      ios_dist_sign_identity: "Apple Distribution: Me",
      ios_dist_profile_uuid: "uuid-1"
    ]

    exec = fn "bash", [path], opts ->
      assert path == script_path
      env = Map.new(opts[:env])
      assert env["DALA_RELEASE_OUTPUT_DIR"] == output_dir
      assert env["DALA_IOS_BUNDLE_ID"] == "com.example.app"
      assert opts[:stderr_to_stdout] == true
      {"ok", 0}
    end

    assert {:ok, ipa_path} =
             Ios.build_ipa(
               load_config: fn -> cfg end,
               check_macos: fn -> :ok end,
               check_xcrun: fn -> :ok end,
               resolve_signing: fn cfg -> {:ok, cfg} end,
               ensure_otp: fn -> {:ok, "/tmp/otp"} end,
               exec: exec,
               output_dir: output_dir,
               script_path: script_path
             )

    assert ipa_path == Path.join(output_dir, "DalaDev.ipa")
    assert File.exists?(script_path)
    assert File.stat!(script_path).mode |> Bitwise.band(0o111) == 0o111
  end

  test "build_ipa/1 returns error when script fails" do
    dir =
      Path.join(System.tmp_dir!(), "dala_release_ios_fail_#{System.unique_integer([:positive])}")

    script_path = Path.join(dir, "release_device.sh")

    result =
      Ios.build_ipa(
        load_config: fn ->
          [
            dala_dir: "/tmp/dala",
            elixir_lib: System.tmp_dir!(),
            bundle_id: "com.example.app",
            ios_team_id: "T",
            ios_dist_sign_identity: "id",
            ios_dist_profile_uuid: "p"
          ]
        end,
        check_macos: fn -> :ok end,
        check_xcrun: fn -> :ok end,
        resolve_signing: fn cfg -> {:ok, cfg} end,
        ensure_otp: fn -> {:ok, "/tmp/otp"} end,
        exec: fn "bash", [_], _ -> {"boom", 1} end,
        output_dir: Path.join(dir, "out"),
        script_path: script_path
      )

    assert {:error, msg} = result
    assert msg =~ "release_device.sh failed"
  end

  test "build_ipa/1 propagates preflight/signing errors" do
    assert {:error, "no mac"} =
             Ios.build_ipa(check_macos: fn -> {:error, "no mac"} end, load_config: fn -> [] end)
  end
end
