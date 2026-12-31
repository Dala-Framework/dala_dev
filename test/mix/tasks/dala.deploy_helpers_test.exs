defmodule Mix.Tasks.Dala.DeployHelpersTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  alias Mix.Tasks.Dala.Deploy

  describe "combine_beam_flags/2" do
    test "nil and nil" do
      assert Deploy.combine_beam_flags(nil, nil) == nil
    end

    test "schedulers only" do
      assert Deploy.combine_beam_flags(4, nil) == "-S 4:4"
    end

    test "flags only are trimmed" do
      assert Deploy.combine_beam_flags(nil, "  -sbwt none  ") == "-sbwt none"
    end

    test "both combined" do
      assert Deploy.combine_beam_flags(2, " -A 4 ") == "-S 2:2 -A 4"
    end
  end

  describe "update_beam_flags_in_config/2" do
    test "replaces existing beam_flags line" do
      content = "import Config\nconfig :dala_dev,\n  dala_dir: \"/x\",\n  beam_flags: nil\n"
      updated = Deploy.update_beam_flags_in_config(content, "-sbwt none")
      assert updated =~ "beam_flags: \"-sbwt none\""
      refute updated =~ "beam_flags: nil"
    end

    test "appends config when missing" do
      content = "import Config\nconfig :dala_dev, dala_dir: \"/x\"\n"
      updated = Deploy.update_beam_flags_in_config(content, "-S 1:1")
      assert updated =~ "config :dala_dev, beam_flags: \"-S 1:1\""
    end
  end

  describe "native build option plumbing" do
    test "passes ios_profile_uuid override into native build opts" do
      opts = Deploy.native_build_opts([ios_profile_uuid: "uuid-123"], [:ios], "device-1", false)

      assert opts[:platforms] == [:ios]
      assert opts[:device] == "device-1"
      assert opts[:all_devices] == false
      assert opts[:ios_profile_uuid] == "uuid-123"
    end

    test "keeps nil ios_profile_uuid when not provided" do
      opts = Deploy.native_build_opts([], [:ios], nil, false)
      assert Keyword.has_key?(opts, :ios_profile_uuid)
      assert opts[:ios_profile_uuid] == nil
    end
  end

  describe "dry-run flags" do
    test "runs with --android and --ios flags" do
      out1 = capture_io(fn -> Deploy.run(["--dry-run", "--android", "--no-native"]) end)
      assert out1 =~ "Dry run"

      out2 = capture_io(fn -> Deploy.run(["--dry-run", "--ios", "--no-native"]) end)
      assert out2 =~ "Dry run"

      out3 = capture_io(fn -> Deploy.run(["--dry-run", "--all", "--no-native"]) end)
      assert out3 =~ "Dry run"
    end

    test "accepts ios_profile_uuid override flag" do
      out =
        capture_io(fn ->
          Deploy.run([
            "--dry-run",
            "--ios",
            "--no-native",
            "--ios-profile-uuid",
            "uuid-override"
          ])
        end)

      assert out =~ "Dry run"
    end

    test "dry-run does not persist beam flags to dala.exs" do
      cwd = File.cwd!()

      dir =
        Path.join(System.tmp_dir!(), "dala_deploy_flags_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)

      original = "import Config\nconfig :dala_dev, dala_dir: \"/x\"\n"
      File.write!(Path.join(dir, "dala.exs"), original)

      on_exit(fn ->
        File.cd!(cwd)
        File.rm_rf!(dir)
      end)

      File.cd!(dir)

      out =
        capture_io(fn ->
          Deploy.run(["--dry-run", "--no-native", "--android", "--schedulers", "2"])
        end)

      assert out =~ "would save"
      assert out =~ "-S 2:2"
      assert File.read!(Path.join(dir, "dala.exs")) == original
    end

    test "dry-run with beam flags does not require dala.exs write" do
      cwd = File.cwd!()

      dir =
        Path.join(System.tmp_dir!(), "dala_deploy_noexs_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)

      on_exit(fn ->
        File.cd!(cwd)
        File.rm_rf!(dir)
      end)

      File.cd!(dir)

      out =
        capture_io(fn ->
          Deploy.run(["--dry-run", "--no-native", "--android", "--beam-flags=-S 1:1"])
        end)

      assert out =~ "Dry run"
      assert out =~ "would save"
    end
  end
end
