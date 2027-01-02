defmodule Mix.Tasks.Dala.OtpTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Mix.Tasks.Dala.Otp

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_otp_task_#{System.unique_integer([:positive])}")
    cache = Path.join(tmp, "cache")
    File.mkdir_p!(cache)

    old_cache = System.get_env("DALA_CACHE_DIR")
    old_archive = System.get_env("DALA_OTP_ARCHIVE_EXT")
    System.put_env("DALA_CACHE_DIR", cache)
    System.put_env("DALA_OTP_ARCHIVE_EXT", "tar.gz")

    on_exit(fn ->
      restore_env("DALA_CACHE_DIR", old_cache)
      restore_env("DALA_OTP_ARCHIVE_EXT", old_archive)
      File.rm_rf!(tmp)
    end)

    {:ok, tmp: tmp, cache: cache}
  end

  test "status lists all supported targets by default" do
    out = capture_io(fn -> Otp.run([]) end)
    assert out =~ "android-arm64"
    assert out =~ "android-arm32"
    assert out =~ "ios-sim"
    assert out =~ "ios-device"
    assert out =~ "missing"
  end

  test "status accepts --target", %{cache: cache} do
    dir = Path.join(cache, "otp-ios-sim-73ba6e0f")
    File.mkdir_p!(Path.join(dir, "erts-16.1"))

    out = capture_io(fn -> Otp.run(["status", "--target", "ios-sim"]) end)
    assert out =~ "ios-sim"
    assert out =~ "valid"
    refute out =~ "android-arm64"
  end

  test "import requires target and tarball" do
    assert_raise Mix.Error, ~r/--target is required/, fn -> Otp.run(["import"]) end

    assert_raise Mix.Error, ~r/--tarball PATH is required/, fn ->
      Otp.run(["import", "--target", "ios-sim"])
    end
  end

  test "import dispatches to importer", %{cache: cache, tmp: tmp} do
    tar = make_tarball(tmp, "ok.tar.gz", DalaDev.Test.AndroidElfFixtures.android_runtime_files())

    out = capture_io(fn -> Otp.run(["import", "--target", "android-arm64", "--tarball", tar]) end)
    assert out =~ "Imported OTP runtime"
    assert File.dir?(Path.join(cache, "otp-android-73ba6e0f/erts-16.1"))
  end

  test "clear removes selected target cache", %{cache: cache} do
    dir = Path.join(cache, "otp-android-arm32-73ba6e0f")
    File.mkdir_p!(Path.join(dir, "erts-16.1"))

    out = capture_io(fn -> Otp.run(["clear", "--target", "android-arm32", "--yes"]) end)
    assert out =~ "Cleared OTP runtime cache"
    refute File.exists?(dir)
  end

  test "clear all removes all otp targets", %{cache: cache} do
    for name <- [
          "otp-android-73ba6e0f",
          "otp-android-arm32-73ba6e0f",
          "otp-ios-sim-73ba6e0f",
          "otp-ios-device-73ba6e0f"
        ] do
      File.mkdir_p!(Path.join([cache, name, "erts-16.1"]))
    end

    out = capture_io(fn -> Otp.run(["clear", "--target", "all", "--yes"]) end)
    assert out =~ "Cleared 4 OTP runtime cache entries"
  end

  test "build dispatches to builder", %{cache: cache, tmp: tmp} do
    scripts = Path.join(tmp, "scripts")
    otp_source = Path.join(tmp, "otp")
    out_dir = Path.join(tmp, "out")
    release_dir = Path.join(tmp, "release")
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
      capture_io(fn ->
        Otp.run([
          "build",
          "--target",
          "android-arm64",
          "--source",
          otp_source,
          "--out-dir",
          out_dir,
          "--scripts-dir",
          scripts,
          "--release-dir",
          release_dir
        ])
      end)

    assert out =~ "Built OTP runtime for android-arm64"
    assert File.dir?(Path.join(cache, "otp-android-73ba6e0f/erts-16.1"))
  end

  test "build with --no-cache skips cache install", %{cache: cache, tmp: tmp} do
    scripts = Path.join(tmp, "scripts")
    otp_source = Path.join(tmp, "otp")
    out_dir = Path.join(tmp, "out")
    release_dir = Path.join(tmp, "release")
    File.mkdir_p!(scripts)
    File.mkdir_p!(otp_source)
    File.mkdir_p!(out_dir)
    File.mkdir_p!(release_dir)
    File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

    write_script(scripts, "xcompile_android.sh", "#!/bin/sh\nexit 0\n")
    write_script(scripts, "tarball_android_arm64.sh", "#!/bin/sh\nexit 0\n")
    make_tarball(out_dir, "otp-android-73ba6e0f.tar.gz", ["erts-16.1/bin/beam.smp"])

    out =
      capture_io(fn ->
        Otp.run([
          "build",
          "--target",
          "android-arm64",
          "--source",
          otp_source,
          "--out-dir",
          out_dir,
          "--scripts-dir",
          scripts,
          "--release-dir",
          release_dir,
          "--no-cache"
        ])
      end)

    assert out =~ "Built OTP runtime for android-arm64 (cache install skipped)"
    assert out =~ "tarball:"
    refute File.exists?(Path.join(cache, "otp-android-73ba6e0f"))
  end

  test "unknown action raises" do
    assert_raise Mix.Error, ~r/Unknown dala.otp action/, fn -> Otp.run(["nope"]) end
  end

  defp make_tarball(dir, name, files) do
    root = Path.join(dir, "root-#{System.unique_integer([:positive])}")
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

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)
end
