defmodule DalaDev.Release.SigningTest do
  use ExUnit.Case, async: true

  alias DalaDev.Release.Signing

  test "resolve_distribution_signing/1 uses explicit identity and profile" do
    cfg = [
      bundle_id: "com.example.app",
      ios_dist_sign_identity: "Apple Distribution: Me (TEAM)",
      ios_dist_profile_uuid: "uuid-1",
      ios_team_id: "TEAM"
    ]

    assert {:ok, resolved} = Signing.resolve_distribution_signing(cfg)
    assert resolved[:ios_dist_sign_identity] == "Apple Distribution: Me (TEAM)"
    assert resolved[:ios_dist_profile_uuid] == "uuid-1"
    assert resolved[:ios_team_id] == "TEAM"
  end

  test "parse_mobileprovision/1 extracts metadata from embedded plist" do
    xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <plist version="1.0"><dict>
      <key>UUID</key><string>abc-123</string>
      <key>application-identifier</key><string>TEAM.com.example.app</string>
      <key>TeamIdentifier</key><array><string>TEAM</string></array>
      <key>ProvisionedDevices</key><array><string>dev</string></array>
    </dict></plist>
    """

    path = tmp_file("profile.mobileprovision", "garbage" <> xml <> "tail")

    assert [
             %{
               uuid: "abc-123",
               app_id: "TEAM.com.example.app",
               team_id: "TEAM",
               provisioned_devices?: true,
               provisions_all_devices?: false
             }
           ] =
             Signing.parse_mobileprovision(path)
  end

  test "parse_mobileprovision/1 returns empty list for invalid file" do
    path = tmp_file("bad.mobileprovision", "not a profile")
    assert [] == Signing.parse_mobileprovision(path)
  end

  test "parse_mobileprovision/1 returns empty list for missing file" do
    assert [] ==
             Signing.parse_mobileprovision(
               "/tmp/nope-#{System.unique_integer([:positive])}.mobileprovision"
             )
  end

  defp tmp_file(name, content) do
    dir = Path.join(System.tmp_dir!(), "dala_signing_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    path = Path.join(dir, name)
    File.write!(path, content)
    path
  end

  describe "auto-detection via seams" do
    import ExUnit.CaptureIO

    test "single Apple Distribution identity is auto-detected" do
      Process.put(:dala_signing_sys_cmd, fn "security", _args, _opts ->
        {"  1) ABC \"Apple Development: Me (TEAM)\"\n  2) DEF \"Apple Distribution: Me (TEAM)\"\n",
         0}
      end)

      on_exit(fn -> Process.delete(:dala_signing_sys_cmd) end)

      assert {:ok, id} =
               Signing.resolve_distribution_signing(
                 bundle_id: "com.example.app",
                 ios_dist_profile_uuid: "U",
                 ios_team_id: "T"
               )

      assert id[:ios_dist_sign_identity] == "Apple Distribution: Me (TEAM)"
    end

    test "no distribution identity returns error" do
      Process.put(:dala_signing_sys_cmd, fn "security", _args, _opts ->
        {"  1) ABC \"Apple Development: Me (TEAM)\"\n", 0}
      end)

      on_exit(fn -> Process.delete(:dala_signing_sys_cmd) end)

      assert {:error, msg} = Signing.resolve_distribution_signing(bundle_id: "com.example.app")
      assert msg =~ "No Apple Distribution"
    end

    test "multiple identities returns error listing choices" do
      Process.put(:dala_signing_sys_cmd, fn "security", _args, _opts ->
        {"  1) ABC \"Apple Distribution: A (T)\"\n  2) DEF \"Apple Distribution: B (T)\"\n", 0}
      end)

      on_exit(fn -> Process.delete(:dala_signing_sys_cmd) end)

      assert {:error, msg} = Signing.resolve_distribution_signing(bundle_id: "com.example.app")
      assert msg =~ "Multiple distribution identities"
    end

    test "security command failure returns error" do
      Process.put(:dala_signing_sys_cmd, fn "security", _args, _opts -> {"boom", 1} end)
      on_exit(fn -> Process.delete(:dala_signing_sys_cmd) end)

      assert {:error, msg} = Signing.resolve_distribution_signing(bundle_id: "com.example.app")
      assert msg =~ "security find-identity failed"
    end

    defp write_profile(dir, name, uuid, app_id, team, extra \\ "") do
      content = """
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict>
        <key>UUID</key><string>#{uuid}</string>
        <key>application-identifier</key><string>#{app_id}</string>
        <key>TeamIdentifier</key><array><string>#{team}</string></array>
        #{extra}
      </dict></plist>
      """

      File.write!(Path.join(dir, name), "junk" <> content <> "tail")
    end

    test "auto-detects exact app store profile and wildcard profile" do
      dir =
        Path.join(System.tmp_dir!(), "dala_signing_dirs_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)

      write_profile(dir, "app.mobileprovision", "U-exact", "TEAM.com.example.app", "TEAM")

      Process.put(:dala_signing_profile_dirs, fn -> [dir] end)
      on_exit(fn -> Process.delete(:dala_signing_profile_dirs) end)

      assert {:ok, resolved} =
               Signing.resolve_distribution_signing(
                 bundle_id: "com.example.app",
                 ios_dist_sign_identity: "Apple Distribution: Me (TEAM)"
               )

      assert resolved[:ios_dist_profile_uuid] == "U-exact"

      # explicit uuid filter
      assert {:ok, {"U-exact", "TEAM"}} =
               Signing.resolve_distribution_signing(
                 bundle_id: "com.example.app",
                 ios_dist_sign_identity: "Apple Distribution: Me (T)",
                 ios_dist_profile_uuid: "U-exact",
                 ios_team_id: "TEAM"
               )
               |> normalize_profile_result()
    end

    test "wildcard profile is chosen when no exact match" do
      dir =
        Path.join(System.tmp_dir!(), "dala_signing_dirs2_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)
      write_profile(dir, "wild.mobileprovision", "U-wild", "TEAM.*", "TEAM")

      write_profile(
        dir,
        "dev.mobileprovision",
        "U-dev",
        "TEAM.com.example.app",
        "TEAM",
        "<key>ProvisionedDevices</key><array><string>d</string></array>"
      )

      Process.put(:dala_signing_profile_dirs, fn -> [dir] end)
      on_exit(fn -> Process.delete(:dala_signing_profile_dirs) end)

      out =
        capture_io(fn ->
          send(
            self(),
            {:res,
             Signing.resolve_distribution_signing(
               bundle_id: "com.example.app",
               ios_dist_sign_identity: "Apple Distribution: Me (TEAM)"
             )}
          )
        end)

      assert_received {:res, {:ok, resolved}}
      assert resolved[:ios_dist_profile_uuid] == "U-wild"
      assert out =~ "wildcard"
    end

    test "no matching profile and multiple profiles return errors" do
      dir =
        Path.join(System.tmp_dir!(), "dala_signing_dirs3_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)
      Process.put(:dala_signing_profile_dirs, fn -> [dir] end)
      on_exit(fn -> Process.delete(:dala_signing_profile_dirs) end)

      assert {:error, msg} =
               Signing.resolve_distribution_signing(
                 bundle_id: "com.example.app",
                 ios_dist_sign_identity: "Apple Distribution: Me (TEAM)"
               )

      assert msg =~ "No App Store provisioning profile"

      write_profile(dir, "a.mobileprovision", "U-a", "TEAM.com.example.app", "TEAM")
      write_profile(dir, "b.mobileprovision", "U-b", "TEAM.com.example.app", "TEAM")

      assert {:error, msg2} =
               Signing.resolve_distribution_signing(
                 bundle_id: "com.example.app",
                 ios_dist_sign_identity: "Apple Distribution: Me (TEAM)"
               )

      assert msg2 =~ "Multiple App Store profiles"
    end

    defp normalize_profile_result({:ok, resolved}),
      do: {:ok, {resolved[:ios_dist_profile_uuid], resolved[:ios_team_id]}}

    defp normalize_profile_result(other), do: other
  end
end
