defmodule DalaDev.OtpDownloaderFallbackTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.OtpDownloader

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_otp_fallback_#{System.unique_integer([:positive])}")
    cache = Path.join(tmp, "cache")
    tar_dir = Path.join(tmp, "tarballs")
    scripts_dir = Path.join(tmp, "scripts")
    otp_source = Path.join(tmp, "otp_source")
    File.mkdir_p!(cache)
    File.mkdir_p!(tar_dir)
    File.mkdir_p!(scripts_dir)
    File.mkdir_p!(otp_source)

    old_cache = System.get_env("DALA_CACHE_DIR")
    old_fallback = System.get_env("DALA_OTP_LOCAL_BUILD_FALLBACK")
    old_source = System.get_env("DALA_OTP_SOURCE")
    old_tar_dir = System.get_env("DALA_OTP_LOCAL_TARBALL_DIR")
    old_archive_ext = System.get_env("DALA_OTP_ARCHIVE_EXT")
    System.put_env("DALA_CACHE_DIR", cache)
    System.delete_env("DALA_OTP_LOCAL_BUILD_FALLBACK")
    System.delete_env("DALA_OTP_SOURCE")
    System.delete_env("DALA_OTP_LOCAL_TARBALL_DIR")
    # Keep fixture tarballs simple; archive format is configurable.
    System.put_env("DALA_OTP_ARCHIVE_EXT", "tar.gz")

    on_exit(fn ->
      restore_env("DALA_CACHE_DIR", old_cache)
      restore_env("DALA_OTP_LOCAL_BUILD_FALLBACK", old_fallback)
      restore_env("DALA_OTP_SOURCE", old_source)
      restore_env("DALA_OTP_LOCAL_TARBALL_DIR", old_tar_dir)
      restore_env("DALA_OTP_ARCHIVE_EXT", old_archive_ext)
      File.rm_rf!(tmp)
    end)

    {:ok,
     tmp: tmp, cache: cache, tar_dir: tar_dir, scripts_dir: scripts_dir, otp_source: otp_source}
  end

  test "cache hit does not download or invoke fallback", %{cache: cache} do
    dir = Path.join(cache, Path.basename(OtpDownloader.android_otp_dir("arm64-v8a")))
    DalaDev.Test.AndroidElfFixtures.write_android_runtime!(dir)

    exec = fn _cmd, _args, _opts -> raise "should not be called" end

    capture_io(fn ->
      assert {:ok, ^dir} = OtpDownloader.ensure_android("arm64-v8a", exec: exec)
    end)
  end

  test "disabled fallback preserves original download error" do
    System.put_env("DALA_OTP_LOCAL_BUILD_FALLBACK", "0")

    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    capture_io(fn ->
      assert {:error, reason} = OtpDownloader.ensure_android("arm64-v8a", exec: exec)
      assert reason =~ "curl failed (exit 22)"
      refute reason =~ "Local OTP build fallback"
    end)
  end

  test "enabled fallback uses local tarball when download fails", %{
    tar_dir: tar_dir,
    cache: cache
  } do
    make_tarball(
      tar_dir,
      "otp-android-73ba6e0f.tar.gz",
      DalaDev.Test.AndroidElfFixtures.android_runtime_files()
    )

    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    capture_io(fn ->
      assert {:ok, dir} =
               OtpDownloader.ensure_android("arm64-v8a",
                 exec: exec,
                 local_tarball_dir: tar_dir
               )

      assert dir == Path.join(cache, "otp-android-73ba6e0f")
      assert File.dir?(Path.join(dir, "erts-16.1"))
    end)
  end

  test "ios device local tarball fallback works for all prebuilt targets shape", %{
    tar_dir: tar_dir
  } do
    make_ios_device_tarball(tar_dir, "otp-ios-device-73ba6e0f.tar.gz")

    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    capture_io(fn ->
      assert {:ok, dir} =
               OtpDownloader.ensure_ios_device(exec: exec, local_tarball_dir: tar_dir)

      assert File.exists?(Path.join(dir, "erts/epmd/src/epmd.c"))
      assert File.exists?(Path.join(dir, "erts/epmd/src/epmd.h"))
    end)
  end

  test "missing local source and no tarball returns actionable combined error", %{
    scripts_dir: scripts_dir
  } do
    exec = fn "curl", _args, _opts -> {:ok, {"curl: (22) 404", 22}} end

    capture_io(fn ->
      assert {:error, reason} =
               OtpDownloader.ensure_ios_sim(
                 exec: exec,
                 local_tarball_dir: "/nope",
                 otp_source: "/nope/source",
                 scripts_dir: scripts_dir
               )

      assert reason =~ "curl failed (exit 22)"
      assert reason =~ "Local OTP build fallback also failed"
      assert reason =~ "local OTP source not found"
      assert reason =~ "DALA_OTP_SOURCE"
    end)
  end

  test "script failure returns actionable combined error", %{
    scripts_dir: scripts_dir,
    otp_source: otp_source,
    tmp: tmp
  } do
    write_script(scripts_dir, "xcompile_ios_sim.sh", "#!/bin/sh\nexit 0\n")
    write_script(scripts_dir, "tarball_ios_sim.sh", "#!/bin/sh\necho boom >&2\nexit 7\n")
    release_dir = Path.join(tmp, "otp-ios-sim")
    File.mkdir_p!(release_dir)
    File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

    exec = fn
      "curl", _args, _opts ->
        {:ok, {"curl: (22) 404", 22}}

      "bash", [script], _opts ->
        if String.ends_with?(script, "xcompile_ios_sim.sh") do
          {:ok, {"boom", 7}}
        else
          {:ok, {"", 0}}
        end
    end

    capture_io(fn ->
      assert {:error, reason} =
               OtpDownloader.ensure_ios_sim(
                 exec: exec,
                 scripts_dir: scripts_dir,
                 otp_source: otp_source,
                 local_tarball_dir: "/nope",
                 ios_sim_release_dir: release_dir
               )

      assert reason =~ "curl failed (exit 22)"
      assert reason =~ "Local OTP build fallback also failed"
      assert reason =~ "xcompile_ios_sim.sh failed (exit 7)"
      assert reason =~ "boom"
    end)
  end

  test "selects ios-device xcompile then tarball scripts when release missing", %{
    scripts_dir: scripts_dir,
    otp_source: otp_source,
    tar_dir: tar_dir,
    tmp: tmp
  } do
    # Make OTP source look like a checkout
    File.write!(Path.join(otp_source, "otp_build"), "")

    write_script(scripts_dir, "xcompile_ios_device.sh", "#!/bin/sh\nexit 0\n")

    write_script(scripts_dir, "tarball_ios_device.sh", """
    #!/bin/sh
    mkdir -p "$OUT_DIR"
    # create a valid ios-device tarball
    tmp=$(mktemp -d)
    mkdir -p "$tmp/erts-16.1/bin" "$tmp/erts/epmd/src"
    touch "$tmp/erts-16.1/bin/beam.smp"
    for f in epmd.c epmd_srv.c epmd_cli.c epmd.h epmd_int.h; do echo x > "$tmp/erts/epmd/src/$f"; done
    tar czf "$OUT_DIR/otp-ios-device-73ba6e0f.tar.gz" -C "$tmp" .
    rm -rf "$tmp"
    exit 0
    """)

    calls = :ets.new(:calls, [:public, :bag])

    try do
      exec = fn
        "curl", _args, _opts ->
          {:ok, {"curl: (22) 404", 22}}

        "bash", [script], opts ->
          :ets.insert(calls, {:bash, Path.basename(script), opts})
          # actually run the script so it can create the tarball
          {out, code} =
            System.cmd("bash", [script], stderr_to_stdout: true, env: Keyword.get(opts, :env, []))

          {:ok, {out, code}}
      end

      capture_io(fn ->
        assert {:ok, dir} =
                 OtpDownloader.ensure_ios_device(
                   exec: exec,
                   scripts_dir: scripts_dir,
                   otp_source: otp_source,
                   local_tarball_dir: tar_dir,
                   local_out_dir: tar_dir,
                   ios_device_release_dir: Path.join(tmp, "missing-release")
                 )

        assert File.dir?(Path.join(dir, "erts-16.1"))
      end)

      basenames = :ets.tab2list(calls) |> Enum.map(fn {:bash, name, _} -> name end)
      assert "xcompile_ios_device.sh" in basenames
      assert "tarball_ios_device.sh" in basenames
      # xcompile runs before tarball
      assert Enum.find_index(basenames, &(&1 == "xcompile_ios_device.sh")) <
               Enum.find_index(basenames, &(&1 == "tarball_ios_device.sh"))
    after
      if :ets.info(calls) != :undefined, do: :ets.delete(calls)
    end
  end

  # ── helpers ────────────────────────────────────────────────────────────────

  defp make_tarball(dir, name, files) do
    root = Path.join(dir, "root_#{System.unique_integer([:positive])}")

    Enum.each(files, fn
      {rel, content} ->
        path = Path.join(root, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)

      rel when is_binary(rel) ->
        path = Path.join(root, rel)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "x")
    end)

    tar = Path.join(dir, name)
    {_, 0} = System.cmd("tar", ["czf", tar, "-C", root, "."])
    File.rm_rf!(root)
    tar
  end

  defp make_ios_device_tarball(dir, name) do
    files = [
      "erts-16.1/bin/beam.smp",
      "erts/epmd/src/epmd.c",
      "erts/epmd/src/epmd_srv.c",
      "erts/epmd/src/epmd_cli.c",
      "erts/epmd/src/epmd.h",
      "erts/epmd/src/epmd_int.h"
    ]

    make_tarball(dir, name, files)
  end

  defp write_script(dir, name, content) do
    path = Path.join(dir, name)
    File.write!(path, content)
    File.chmod!(path, 0o755)
    path
  end

  test "selects expected end-to-end scripts per target", %{
    scripts_dir: scripts_dir,
    otp_source: otp_source,
    tmp: tmp
  } do
    for script <- [
          "xcompile_android.sh",
          "tarball_android_arm64.sh",
          "xcompile_android_arm32.sh",
          "tarball_android_arm32.sh",
          "xcompile_ios_sim.sh",
          "tarball_ios_sim.sh"
        ] do
      write_script(scripts_dir, script, "#!/bin/sh\nexit 0\n")
    end

    File.write!(Path.join(otp_source, "otp_build"), "#!/bin/sh\n")

    release_android = Path.join(tmp, "otp-android")
    release_android32 = Path.join(tmp, "otp-android-arm32")
    release_sim = Path.join(tmp, "otp-ios-sim")
    Enum.each([release_android, release_android32, release_sim], &File.mkdir_p!/1)

    cases = [
      {:android, "arm64-v8a", "xcompile_android.sh", "tarball_android_arm64.sh",
       [android_release_dir: release_android]},
      {:android, "armeabi-v7a", "xcompile_android_arm32.sh", "tarball_android_arm32.sh",
       [android_arm32_release_dir: release_android32]},
      {:ios_sim, nil, "xcompile_ios_sim.sh", "tarball_ios_sim.sh",
       [ios_sim_release_dir: release_sim]}
    ]

    Enum.each(cases, fn {kind, abi, xcompile_script, tarball_script, extra} ->
      calls = :ets.new(:calls, [:public, :ordered_set])

      exec = fn
        "curl", _args, _opts ->
          {:ok, {"curl: (22) 404", 22}}

        "bash", [script], opts ->
          idx = :ets.info(calls, :size)
          :ets.insert(calls, {idx, Path.basename(script), opts})
          {:ok, {"", 0}}
      end

      capture_io(fn ->
        _ =
          case kind do
            :android ->
              OtpDownloader.ensure_android(
                abi,
                [
                  exec: exec,
                  scripts_dir: scripts_dir,
                  otp_source: otp_source,
                  local_tarball_dir: "/nope",
                  local_out_dir: tmp
                ] ++
                  extra
              )

            :ios_sim ->
              OtpDownloader.ensure_ios_sim(
                [
                  exec: exec,
                  scripts_dir: scripts_dir,
                  otp_source: otp_source,
                  local_tarball_dir: "/nope",
                  local_out_dir: tmp
                ] ++
                  extra
              )
          end
      end)

      basenames = calls |> :ets.tab2list() |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
      assert basenames == [xcompile_script, tarball_script]

      [{_, _, x_opts} | _] = calls |> :ets.tab2list() |> Enum.sort_by(&elem(&1, 0))
      env = Map.new(Keyword.get(x_opts, :env, []))
      assert env["OTP_SRC"] == otp_source
      assert env["HASH"] == "73ba6e0f"
      assert env["OUT_DIR"] == tmp
      :ets.delete(calls)
    end)
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)
end
