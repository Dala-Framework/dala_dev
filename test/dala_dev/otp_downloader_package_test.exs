defmodule DalaDev.OtpDownloaderPackageTest do
  use ExUnit.Case, async: false

  alias DalaDev.OtpDownloader

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_otp_pkg_#{System.unique_integer([:positive])}")
    cache = Path.join(tmp, "cache")
    File.mkdir_p!(cache)

    old_cache = System.get_env("DALA_CACHE_DIR")
    old_archive_ext = System.get_env("DALA_OTP_ARCHIVE_EXT")
    System.put_env("DALA_CACHE_DIR", cache)
    System.put_env("DALA_OTP_ARCHIVE_EXT", "tar.gz")

    on_exit(fn ->
      if old_cache,
        do: System.put_env("DALA_CACHE_DIR", old_cache),
        else: System.delete_env("DALA_CACHE_DIR")

      if old_archive_ext,
        do: System.put_env("DALA_OTP_ARCHIVE_EXT", old_archive_ext),
        else: System.delete_env("DALA_OTP_ARCHIVE_EXT")

      File.rm_rf!(tmp)
    end)

    {:ok, cache: cache}
  end

  test "targets/0 returns canonical supported targets in order" do
    assert OtpDownloader.targets() == ["android-arm64", "android-arm32", "ios-sim", "ios-device"]
  end

  test "target_info/1 returns cache metadata for each supported target", %{cache: cache} do
    for {id, expected_name} <- [
          {"android-arm64", "otp-android-73ba6e0f"},
          {"android-arm32", "otp-android-arm32-73ba6e0f"},
          {"ios-sim", "otp-ios-sim-73ba6e0f"},
          {"ios-device", "otp-ios-device-73ba6e0f"}
        ] do
      assert {:ok, info} = OtpDownloader.target_info(id)
      assert info.id == id
      assert info.name == expected_name
      assert info.cache_dir == Path.join(cache, expected_name)
      assert info.tarball =~ expected_name
      assert info.cache_base == cache
    end
  end

  test "target_info/1 accepts legacy aliases" do
    assert {:ok, %{id: "android-arm64"}} = OtpDownloader.target_info("arm64-v8a")
    assert {:ok, %{id: "android-arm32"}} = OtpDownloader.target_info("armeabi-v7a")
    assert {:ok, %{id: "ios-sim"}} = OtpDownloader.target_info("ios_sim")
    assert {:ok, %{id: "ios-device"}} = OtpDownloader.target_info("ios_device")
  end

  test "target_info/1 rejects unknown target" do
    assert {:error, reason} = OtpDownloader.target_info("wat")
    assert reason =~ "unknown OTP target"
    assert reason =~ "android-arm64"
  end

  describe "status/1" do
    test "reports missing target", %{cache: _cache} do
      assert {:ok, info} = OtpDownloader.status("android-arm64")
      assert info.status == :missing
      assert info.present? == false
      assert info.valid? == false
    end

    test "reports valid target when cache dir has expected contents", %{cache: cache} do
      dir = Path.join(cache, "otp-android-73ba6e0f")
      DalaDev.Test.AndroidElfFixtures.write_android_runtime!(dir)

      assert {:ok, info} = OtpDownloader.status("android-arm64")
      assert info.status == :valid
      assert info.valid?
    end

    test "reports invalid target when directory exists but runtime is unusable", %{cache: cache} do
      dir = Path.join(cache, "otp-ios-device-73ba6e0f")
      File.mkdir_p!(dir)
      File.write!(Path.join(dir, "junk.txt"), "x")

      assert {:ok, info} = OtpDownloader.status("ios-device")
      assert info.status == :invalid
      assert info.present?
      refute info.valid?
    end

    test "reports invalid when Android OTP runtime has misaligned ERTS helpers", %{cache: cache} do
      dir = Path.join(cache, "otp-android-73ba6e0f")
      File.mkdir_p!(Path.join([dir, "erts-16.1", "bin"]))

      for {rel, content} <- DalaDev.Test.AndroidElfFixtures.android_runtime_files(0x1000) do
        path = Path.join(dir, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)
      end

      assert {:ok, info} = OtpDownloader.status("android-arm64")
      assert info.status == :invalid
      refute info.valid?
      assert info.validation_error =~ "16 KB"
      assert info.validation_error =~ "mix dala.otp"
    end

    test "reports all targets" do
      assert {:ok, statuses} = OtpDownloader.status(:all)
      assert length(statuses) == 4
      assert Enum.map(statuses, & &1.id) == OtpDownloader.targets()
      assert Enum.all?(statuses, &(&1.status == :missing))
    end
  end

  describe "clear_cache/1" do
    test "clears a single target cache", %{cache: cache} do
      arm64 = Path.join(cache, "otp-android-73ba6e0f")
      arm32 = Path.join(cache, "otp-android-arm32-73ba6e0f")
      File.mkdir_p!(Path.join(arm64, "erts-16.1"))
      File.mkdir_p!(Path.join(arm32, "erts-16.1"))

      assert :ok = OtpDownloader.clear_cache("android-arm64")
      refute File.exists?(arm64)
      assert File.dir?(arm32)
    end

    test "clears all OTP target caches but leaves unrelated cache entries", %{cache: cache} do
      for name <- [
            "otp-android-73ba6e0f",
            "otp-android-arm32-73ba6e0f",
            "otp-ios-sim-73ba6e0f",
            "otp-ios-device-73ba6e0f"
          ] do
        File.mkdir_p!(Path.join([cache, name, "erts-16.1"]))
      end

      unrelated = Path.join(cache, "elixir_make")
      File.mkdir_p!(unrelated)
      File.write!(Path.join(unrelated, "keep.txt"), "ok")

      assert {:ok, cleared} = OtpDownloader.clear_cache(:all)
      assert length(cleared) == 4

      for name <- [
            "otp-android-73ba6e0f",
            "otp-android-arm32-73ba6e0f",
            "otp-ios-sim-73ba6e0f",
            "otp-ios-device-73ba6e0f"
          ] do
        refute File.exists?(Path.join(cache, name))
      end

      assert File.exists?(Path.join(unrelated, "keep.txt"))
    end

    test "clearing missing target is ok" do
      assert :ok = OtpDownloader.clear_cache("ios-sim")
    end
  end

  describe "import_tarball/3" do
    test "imports a valid tarball into target cache", %{cache: cache} do
      tar =
        make_tarball(
          cache,
          "import-android.tar.gz",
          DalaDev.Test.AndroidElfFixtures.android_runtime_files()
        )

      assert {:ok, dir} = OtpDownloader.import_tarball("android-arm64", tar)
      assert dir == Path.join(cache, "otp-android-73ba6e0f")
      assert File.dir?(Path.join(dir, "erts-16.1"))
    end

    test "rejects missing tarball" do
      assert {:error, reason} =
               OtpDownloader.import_tarball("android-arm64", "/nope/missing.tar.gz")

      assert reason =~ "not found"
    end

    test "rejects invalid tarball and leaves no broken cache entry", %{cache: cache} do
      tar = make_tarball(cache, "bad.tar.gz", ["bin/not-erts.txt"])

      assert {:error, reason} = OtpDownloader.import_tarball("android-arm64", tar)
      assert reason =~ "not valid" or reason =~ "erts"

      refute File.exists?(Path.join(cache, "otp-android-73ba6e0f"))
    end

    test "rejects ios-device tarball missing required extras and cleans up", %{cache: cache} do
      tar = make_tarball(cache, "ios-device-bad.tar.gz", ["erts-16.1/bin/beam.smp"])

      assert {:error, reason} = OtpDownloader.import_tarball("ios-device", tar)
      assert reason =~ "not valid"
      refute File.exists?(Path.join(cache, "otp-ios-device-73ba6e0f"))
    end

    test "rejects Android tarball with misaligned ERTS helpers and cleans up", %{cache: cache} do
      tar =
        make_tarball(
          cache,
          "android-bad-16k.tar.gz",
          DalaDev.Test.AndroidElfFixtures.android_runtime_files(0x1000)
        )

      assert {:error, reason} = OtpDownloader.import_tarball("android-arm64", tar)
      assert reason =~ "16 KB" or reason =~ "16KB" or reason =~ "not 16 KB"
      assert reason =~ "erl_child_setup" or reason =~ "epmd" or reason =~ "inet_gethost"
      assert reason =~ "mix dala.otp"
      refute File.exists?(Path.join(cache, "otp-android-73ba6e0f"))
    end
  end

  defp make_tarball(dir, name, files) do
    root = Path.join(dir, "build-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    Enum.each(files, fn
      {rel, content} ->
        path = Path.join(root, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)

      rel when is_binary(rel) ->
        path = Path.join(root, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "ok")
    end)

    tar = Path.join(dir, name)
    {_, 0} = System.cmd("tar", ["czf", tar, "-C", root, "."])
    File.rm_rf!(root)
    tar
  end

  defp write_script(dir, name, content) do
    path = Path.join(dir, name)
    File.write!(path, content)
    File.chmod!(path, 0o755)
    path
  end

  test "explicit local tarball path is used before remote download fallback", %{cache: cache} do
    tar =
      make_tarball(
        cache,
        "explicit.tar.gz",
        DalaDev.Test.AndroidElfFixtures.android_runtime_files()
      )

    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    out =
      ExUnit.CaptureIO.capture_io(fn ->
        assert {:ok, dir} =
                 OtpDownloader.ensure_android("arm64-v8a", exec: exec, local_tarball: tar)

        assert dir == Path.join(cache, "otp-android-73ba6e0f")
      end)

    assert out =~ "Using local OTP tarball"
  end

  test "explicit local tarball path takes precedence over env tarball dir", %{cache: cache} do
    env_dir = Path.join(cache, "env")
    File.mkdir_p!(env_dir)

    _env_tar =
      make_tarball(
        env_dir,
        "otp-android-73ba6e0f.tar.gz",
        DalaDev.Test.AndroidElfFixtures.android_runtime_files()
      )

    explicit =
      make_tarball(
        cache,
        "explicit.tar.gz",
        DalaDev.Test.AndroidElfFixtures.android_runtime_files()
      )

    System.put_env("DALA_OTP_LOCAL_TARBALL_DIR", env_dir)

    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    ExUnit.CaptureIO.capture_io(fn ->
      assert {:ok, dir} =
               OtpDownloader.ensure_android("arm64-v8a", exec: exec, local_tarball: explicit)

      assert dir == Path.join(cache, "otp-android-73ba6e0f")
    end)
  after
    System.delete_env("DALA_OTP_LOCAL_TARBALL_DIR")
  end

  describe "build/2" do
    test "builds target end-to-end and caches runtime by default", %{cache: cache} do
      tmp = Path.join(cache, "tmp")
      scripts = Path.join(tmp, "scripts")
      otp_source = Path.join(tmp, "otp")
      out_dir = Path.join(tmp, "out")
      release_dir = Path.join(tmp, "otp-android")
      File.mkdir_p!(scripts)
      File.mkdir_p!(otp_source)
      File.mkdir_p!(out_dir)
      File.mkdir_p!(release_dir)
      File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

      write_script(scripts, "xcompile_android.sh", "#!/bin/sh\nexit 0\n")
      write_script(scripts, "tarball_android_arm64.sh", "#!/bin/sh\nexit 0\n")

      _tar =
        make_tarball(
          out_dir,
          "otp-android-73ba6e0f.tar.gz",
          DalaDev.Test.AndroidElfFixtures.android_runtime_files()
        )

      out =
        ExUnit.CaptureIO.capture_io(fn ->
          assert {:ok, result} =
                   OtpDownloader.build("android-arm64",
                     scripts_dir: scripts,
                     otp_source: otp_source,
                     local_out_dir: out_dir,
                     android_release_dir: release_dir
                   )

          assert result.target == "android-arm64"
          assert result.cache_dir == Path.join(cache, "otp-android-73ba6e0f")
          assert File.dir?(Path.join(result.cache_dir, "erts-16.1"))
          assert is_binary(result.tarball)
        end)

      assert out =~ "Running local OTP build script"
    end

    test "build plans end-to-end scripts for all supported targets", %{cache: cache} do
      tmp = Path.join(cache, "tmp")
      scripts = Path.join(tmp, "scripts")
      otp_source = Path.join(tmp, "otp")
      out_dir = Path.join(tmp, "out")
      File.mkdir_p!(scripts)
      File.mkdir_p!(otp_source)
      File.mkdir_p!(out_dir)
      File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

      targets = [
        {"android-arm64", "xcompile_android.sh", "tarball_android_arm64.sh",
         "otp-android-73ba6e0f.tar.gz", DalaDev.Test.AndroidElfFixtures.android_runtime_files()},
        {"android-arm32", "xcompile_android_arm32.sh", "tarball_android_arm32.sh",
         "otp-android-arm32-73ba6e0f.tar.gz",
         DalaDev.Test.AndroidElfFixtures.android_runtime_files()},
        {"ios-sim", "xcompile_ios_sim.sh", "tarball_ios_sim.sh", "otp-ios-sim-73ba6e0f.tar.gz",
         ["erts-16.1/bin/beam.smp"]},
        {"ios-device", "xcompile_ios_device.sh", "tarball_ios_device.sh",
         "otp-ios-device-73ba6e0f.tar.gz",
         [
           "erts-16.1/bin/beam.smp",
           "erts/epmd/src/epmd.c",
           "erts/epmd/src/epmd_srv.c",
           "erts/epmd/src/epmd_cli.c",
           "erts/epmd/src/epmd.h",
           "erts/epmd/src/epmd_int.h"
         ]}
      ]

      Enum.each(targets, fn {target, xcompile, tar_script, tar_name, tar_files} ->
        write_script(scripts, xcompile, "#!/bin/sh\nexit 0\n")
        write_script(scripts, tar_script, "#!/bin/sh\nexit 0\n")
        make_tarball(out_dir, tar_name, tar_files)

        calls = :ets.new(:calls, [:public, :bag])

        exec = fn _cmd, args, _opts ->
          script = args |> List.first() |> Path.basename()
          :ets.insert(calls, {:call, script})
          {:ok, {"", 0}}
        end

        out =
          ExUnit.CaptureIO.capture_io(fn ->
            assert {:ok, result} =
                     OtpDownloader.build(target,
                       scripts_dir: scripts,
                       otp_source: otp_source,
                       local_out_dir: out_dir,
                       android_release_dir: Path.join(tmp, "android"),
                       android_arm32_release_dir: Path.join(tmp, "android-arm32"),
                       ios_sim_release_dir: Path.join(tmp, "ios-sim"),
                       ios_device_release_dir: Path.join(tmp, "ios-device"),
                       exec: exec
                     )

            assert result.target == target
          end)

        scripts_called = calls |> :ets.lookup(:call) |> Enum.map(fn {:call, s} -> s end)
        :ets.delete(calls)

        assert scripts_called == [xcompile, tar_script]
        assert out =~ "Running local OTP build script: #{xcompile}"
        assert out =~ "Running local OTP build script: #{tar_script}"
      end)
    end

    test "reports missing source prerequisite before build", %{cache: cache} do
      tmp = Path.join(cache, "tmp")
      scripts = Path.join(tmp, "scripts")
      otp_source = Path.join(tmp, "otp-missing")
      out_dir = Path.join(tmp, "out")
      File.mkdir_p!(scripts)
      File.mkdir_p!(out_dir)

      write_script(scripts, "xcompile_android.sh", "#!/bin/sh\nexit 0\n")
      write_script(scripts, "tarball_android_arm64.sh", "#!/bin/sh\nexit 0\n")

      ExUnit.CaptureIO.capture_io(fn ->
        assert {:error, reason} =
                 OtpDownloader.build("android-arm64",
                   scripts_dir: scripts,
                   otp_source: otp_source,
                   local_out_dir: out_dir,
                   android_release_dir: Path.join(tmp, "otp-android")
                 )

        assert reason =~ "local OTP source not found"
      end)
    end

    test "reports build failure with actionable detail", %{cache: cache} do
      tmp = Path.join(cache, "tmp")
      scripts = Path.join(tmp, "scripts")
      otp_source = Path.join(tmp, "otp")
      out_dir = Path.join(tmp, "out")
      release_dir = Path.join(tmp, "otp-android")
      File.mkdir_p!(scripts)
      File.mkdir_p!(otp_source)
      File.mkdir_p!(out_dir)
      File.mkdir_p!(release_dir)
      File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

      write_script(scripts, "xcompile_android.sh", "#!/bin/sh\nexit 0\n")
      write_script(scripts, "tarball_android_arm64.sh", "#!/bin/sh\necho boom >&2\nexit 7\n")

      ExUnit.CaptureIO.capture_io(fn ->
        assert {:error, reason} =
                 OtpDownloader.build("android-arm64",
                   scripts_dir: scripts,
                   otp_source: otp_source,
                   local_out_dir: out_dir,
                   android_release_dir: release_dir
                 )

        assert reason =~ "tarball_android_arm64.sh failed (exit 7)"
        assert reason =~ "boom"
      end)
    end

    test "build with cache disabled skips cache install but returns tarball", %{cache: cache} do
      tmp = Path.join(cache, "tmp")
      scripts = Path.join(tmp, "scripts")
      otp_source = Path.join(tmp, "otp")
      out_dir = Path.join(tmp, "out")
      release_dir = Path.join(tmp, "otp-android")
      File.mkdir_p!(scripts)
      File.mkdir_p!(otp_source)
      File.mkdir_p!(out_dir)
      File.mkdir_p!(release_dir)
      File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

      write_script(scripts, "xcompile_android.sh", "#!/bin/sh\nexit 0\n")
      write_script(scripts, "tarball_android_arm64.sh", "#!/bin/sh\nexit 0\n")

      make_tarball(
        out_dir,
        "otp-android-73ba6e0f.tar.gz",
        DalaDev.Test.AndroidElfFixtures.android_runtime_files()
      )

      out =
        ExUnit.CaptureIO.capture_io(fn ->
          assert {:ok, result} =
                   OtpDownloader.build("android-arm64",
                     scripts_dir: scripts,
                     otp_source: otp_source,
                     local_out_dir: out_dir,
                     android_release_dir: release_dir,
                     cache: false
                   )

          assert result.target == "android-arm64"
          assert result.cached? == false
          assert result.cache_dir == nil
          assert String.ends_with?(result.tarball, "otp-android-73ba6e0f.tar.gz")
          refute File.exists?(Path.join(cache, "otp-android-73ba6e0f"))
        end)

      assert out =~ "Running local OTP build script"
    end
  end

  describe "tar.lz extraction" do
    test "imports a valid .tar.lz tarball by stripping the single top-level dir", %{cache: cache} do
      assert_tarlz_available!()

      tar =
        make_tarlz_tarball(
          cache,
          "import-android.tar.lz",
          DalaDev.Test.AndroidElfFixtures.android_runtime_files()
        )

      assert {:ok, dir} = OtpDownloader.import_tarball("android-arm64", tar)
      assert dir == Path.join(cache, "otp-android-73ba6e0f")
      assert File.dir?(Path.join(dir, "erts-16.1"))
      refute File.exists?(dir <> ".extract_tmp_1")
    end

    test "rejects .tar.lz tarball with unexpected top-level layout and cleans up", %{cache: cache} do
      assert_tarlz_available!()

      tar =
        make_tarlz_tarball_flat(cache, "bad-layout.tar.lz", [
          "erts-16.1/bin/beam.smp",
          "extra.txt"
        ])

      assert {:error, reason} = OtpDownloader.import_tarball("android-arm64", tar)
      assert reason =~ "unexpected top-level layout"
      refute File.exists?(Path.join(cache, "otp-android-73ba6e0f"))
    end
  end

  defp make_tarlz_tarball(dir, name, files) do
    root = Path.join(dir, "build-#{System.unique_integer([:positive])}")
    wrapped = Path.join(root, "otp-top")
    File.mkdir_p!(wrapped)

    Enum.each(files, fn
      {rel, content} ->
        path = Path.join(wrapped, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)

      rel when is_binary(rel) ->
        path = Path.join(wrapped, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "ok")
    end)

    tar = Path.join(dir, name)
    {_, 0} = System.cmd("tarlz", ["-cf", tar, "-C", root, "otp-top"])
    File.rm_rf!(root)
    tar
  end

  defp make_tarlz_tarball_flat(dir, name, _files) do
    root = Path.join(dir, "build-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "one"))
    File.mkdir_p!(Path.join(root, "two"))
    File.write!(Path.join(root, "one/file.txt"), "ok")
    File.write!(Path.join(root, "two/file.txt"), "ok")

    tar = Path.join(dir, name)
    {_, 0} = System.cmd("tarlz", ["-cf", tar, "-C", root, "one", "two"])
    File.rm_rf!(root)
    tar
  end

  defp assert_tarlz_available! do
    case System.find_executable("tarlz") do
      nil -> flunk("tarlz is required for .tar.lz extraction tests")
      _ -> :ok
    end
  end
end
