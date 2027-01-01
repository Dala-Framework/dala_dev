defmodule DalaDev.OtpDownloaderTest do
  use ExUnit.Case, async: true

  alias DalaDev.OtpDownloader

  describe "android_otp_dir/1" do
    test "default (no arg) returns arm64 path" do
      assert OtpDownloader.android_otp_dir() == OtpDownloader.android_otp_dir("arm64-v8a")
    end

    test "arm64-v8a returns a path containing the arm64 artifact name" do
      path = OtpDownloader.android_otp_dir("arm64-v8a")
      assert path =~ "otp-android-"
      refute path =~ "arm32"
    end

    test "armeabi-v7a returns a path containing the arm32 artifact name" do
      path = OtpDownloader.android_otp_dir("armeabi-v7a")
      assert path =~ "otp-android-arm32-"
    end

    test "unknown ABI falls back to arm64 path" do
      assert OtpDownloader.android_otp_dir("x86") == OtpDownloader.android_otp_dir("arm64-v8a")
    end

    test "arm64 and arm32 paths are distinct" do
      refute OtpDownloader.android_otp_dir("arm64-v8a") ==
               OtpDownloader.android_otp_dir("armeabi-v7a")
    end

    test "arm32 path ends inside the standard cache directory" do
      cache = Path.join([System.get_env("HOME"), ".dala", "cache"])
      assert String.starts_with?(OtpDownloader.android_otp_dir("armeabi-v7a"), cache)
    end
  end

  # ── valid_otp_dir?/2 ────────────────────────────────────────────────
  #
  # The Android and iOS-sim tarballs only need an `erts-*/` to be considered
  # valid. The iOS-device tarball additionally must ship EPMD source files —
  # `mix dala.deploy --native` static-links EPMD into the iOS app and there's
  # nowhere else to source those .c files from. The (c) tarball-schema bump
  # adds them under `erts/epmd/src/`; older caches without the source files
  # are treated as invalid so they auto-redownload.

  describe "valid_otp_dir?/2" do
    setup do
      tmp = Path.join(System.tmp_dir!(), "otp_validity_#{System.unique_integer([:positive])}")
      File.mkdir_p!(tmp)
      on_exit(fn -> File.rm_rf!(tmp) end)
      {:ok, tmp: tmp}
    end

    test "Android tarball: requires erts-* and 16KB-aligned ERTS helpers", %{tmp: tmp} do
      DalaDev.Test.AndroidElfFixtures.write_android_runtime!(tmp)
      assert OtpDownloader.valid_otp_dir?(tmp, "otp-android-73ba6e0f")
      assert OtpDownloader.valid_otp_dir?(tmp, "otp-android-arm32-73ba6e0f")

      # erts-* alone is not enough for Android targets.
      tmp2 = Path.join(tmp, "plain")
      File.mkdir_p!(Path.join(tmp2, "erts-16.1"))
      refute OtpDownloader.valid_otp_dir?(tmp2, "otp-android-73ba6e0f")
    end

    test "iOS sim tarball: erts-* alone is enough", %{tmp: tmp} do
      File.mkdir_p!(Path.join(tmp, "erts-16.1"))
      assert OtpDownloader.valid_otp_dir?(tmp, "otp-ios-sim-73ba6e0f")
    end

    test "iOS device tarball: needs erts-* AND EPMD .c sources AND .h headers",
         %{tmp: tmp} do
      File.mkdir_p!(Path.join(tmp, "erts-16.1"))
      File.mkdir_p!(Path.join(tmp, "erts/epmd/src"))

      # No EPMD source yet — fails.
      refute OtpDownloader.valid_otp_dir?(tmp, "otp-ios-device-73ba6e0f")

      # All three .c files present, but no headers — still fails. This is the
      # regression we're guarding against: a tarball with sources but no
      # headers extracts cleanly but breaks at clang time with `'epmd.h' file
      # not found`. Validation must catch it.
      for rel <- ~w[epmd.c epmd_srv.c epmd_cli.c] do
        File.write!(Path.join(tmp, "erts/epmd/src/#{rel}"), "")
      end

      refute OtpDownloader.valid_otp_dir?(tmp, "otp-ios-device-73ba6e0f")

      # Add headers — now passes.
      for rel <- ~w[epmd.h epmd_int.h] do
        File.write!(Path.join(tmp, "erts/epmd/src/#{rel}"), "")
      end

      assert OtpDownloader.valid_otp_dir?(tmp, "otp-ios-device-73ba6e0f")
    end

    test "iOS device tarball: missing any one required file invalidates", %{tmp: tmp} do
      required = ~w[epmd.c epmd_srv.c epmd_cli.c epmd.h epmd_int.h]

      for missing <- required do
        File.rm_rf!(tmp)
        File.mkdir_p!(Path.join(tmp, "erts-16.1"))
        File.mkdir_p!(Path.join(tmp, "erts/epmd/src"))

        for rel <- required, rel != missing do
          File.write!(Path.join(tmp, "erts/epmd/src/#{rel}"), "")
        end

        refute OtpDownloader.valid_otp_dir?(tmp, "otp-ios-device-73ba6e0f"),
               "expected invalid when #{missing} is missing"
      end
    end

    test "no erts-* dir → invalid regardless of name", %{tmp: tmp} do
      refute OtpDownloader.valid_otp_dir?(tmp, "otp-android-73ba6e0f")
      refute OtpDownloader.valid_otp_dir?(tmp, "otp-ios-device-73ba6e0f")
      refute OtpDownloader.valid_otp_dir?(tmp, "otp-ios-sim-73ba6e0f")
    end

    test "non-existent dir → invalid" do
      refute OtpDownloader.valid_otp_dir?("/nonexistent/path", "otp-ios-device-73ba6e0f")
    end
  end

  describe "resolve_scripts_dir/1" do
    test "uses explicit scripts_dir when it exists" do
      dir = tmp_scripts_dir!("explicit")

      assert {:ok, ^dir} = OtpDownloader.resolve_scripts_dir(scripts_dir: dir)
    end

    test "returns actionable error when explicit scripts_dir is missing" do
      missing = Path.join(System.tmp_dir!(), "no-such-dala-scripts-#{System.unique_integer([:positive])}")

      assert {:error, message} = OtpDownloader.resolve_scripts_dir(scripts_dir: missing)
      assert message =~ "local OTP build scripts dir not found"
      assert message =~ missing
    end

    test "finds scripts from source checkout cwd fallback" do
      cwd = tmp_project_with_scripts!("checkout")

      assert {:ok, dir} =
               OtpDownloader.resolve_scripts_dir(
                 app_dir: tmp_empty!("app"),
                 cwd: cwd,
                 deps_paths: %{}
               )

      assert dir == Path.join(cwd, "scripts/release")
    end

    test "finds scripts from dependency path when app/cwd candidates are missing" do
      dep = tmp_project_with_scripts!("dep")

      assert {:ok, dir} =
               OtpDownloader.resolve_scripts_dir(
                 app_dir: tmp_empty!("app"),
                 cwd: tmp_empty!("cwd"),
                 deps_paths: %{dala_dev: dep}
               )

      assert dir == Path.join(dep, "scripts/release")
    end

    test "finds scripts from deps/dala_dev under cwd when other candidates are missing" do
      cwd = tmp_empty!("consumer")
      dep_scripts = Path.join([cwd, "deps", "dala_dev", "scripts", "release"])
      File.mkdir_p!(dep_scripts)

      assert {:ok, dir} =
               OtpDownloader.resolve_scripts_dir(
                 app_dir: tmp_empty!("app"),
                 cwd: cwd,
                 deps_paths: %{}
               )

      assert dir == dep_scripts
    end

    test "reports searched locations and remediation when scripts are unavailable" do
      app_dir = tmp_empty!("app")
      cwd = tmp_empty!("cwd")
      dep = tmp_empty!("dep")

      assert {:error, message} =
               OtpDownloader.resolve_scripts_dir(
                 app_dir: app_dir,
                 cwd: cwd,
                 deps_paths: %{dala_dev: dep}
               )

      assert message =~ "local OTP build scripts not found. Searched:"
      assert message =~ Path.join(app_dir, "scripts/release")
      assert message =~ Path.join(cwd, "scripts/release")
      assert message =~ Path.join(dep, "scripts/release")
      assert message =~ Path.join(cwd, "deps/dala_dev/scripts/release")
      assert message =~ "--scripts-dir PATH"
      assert message =~ "DALA_OTP_LOCAL_TARBALL_DIR"
    end
  end

  defp tmp_project_with_scripts!(prefix) do
    root = tmp_empty!(prefix)
    File.mkdir_p!(Path.join(root, "scripts/release"))
    root
  end

  defp tmp_scripts_dir!(prefix) do
    dir = Path.join(System.tmp_dir!(), "dala-#{prefix}-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    dir
  end

  defp tmp_empty!(prefix) do
    dir = Path.join(System.tmp_dir!(), "dala-#{prefix}-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    dir
  end
end
