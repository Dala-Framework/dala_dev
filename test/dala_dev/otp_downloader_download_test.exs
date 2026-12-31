defmodule DalaDev.OtpDownloaderDownloadTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.OtpDownloader

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_otp_dl_#{System.unique_integer([:positive])}")
    bin = Path.join(tmp, "bin")
    cache = Path.join(tmp, "cache")
    fail_marker = Path.join(tmp, "curl_fail")

    File.mkdir_p!(bin)
    File.mkdir_p!(cache)

    write_script(bin, "curl", """
    #!/bin/sh
    dest=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -o) dest="$2"; shift 2 ;;
        *) shift ;;
      esac
    done
    if [ -f "#{fail_marker}" ]; then
      echo "curl: (22) fake failure"
      exit 22
    fi
    printf 'fake-tarball' > "$dest"
    """)

    write_script(bin, "tar", """
    #!/bin/sh
    dest=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -C) dest="$2"; shift 2 ;;
        *) shift ;;
      esac
    done
    mkdir -p "$dest/erts-fake"
    """)

    old_path = System.get_env("PATH")
    old_cache = System.get_env("DALA_CACHE_DIR")
    old_archive_ext = System.get_env("DALA_OTP_ARCHIVE_EXT")
    System.put_env("PATH", bin <> ":" <> (old_path || ""))
    System.put_env("DALA_CACHE_DIR", cache)
    # Keep test hermetic; extraction command follows extension.
    System.put_env("DALA_OTP_ARCHIVE_EXT", "tar.gz")

    on_exit(fn ->
      restore_env("PATH", old_path)
      restore_env("DALA_CACHE_DIR", old_cache)
      restore_env("DALA_OTP_ARCHIVE_EXT", old_archive_ext)
      File.rm_rf!(tmp)
    end)

    {:ok, cache: cache, fail_marker: fail_marker}
  end

  test "ensure_android downloads and extracts OTP into an empty cache", %{cache: cache} do
    capture_io(fn ->
      assert {:ok, dir} = OtpDownloader.ensure_android("arm64-v8a")
      assert dir == Path.join(cache, Path.basename(OtpDownloader.android_otp_dir("arm64-v8a")))
      assert File.dir?(Path.join(dir, "erts-fake"))
    end)
  end

  test "ensure_android reports curl failure and cleans up", %{fail_marker: fail_marker} do
    File.write!(fail_marker, "")

    capture_io(fn ->
      assert {:error, reason} = OtpDownloader.ensure_android("arm64-v8a")
      assert reason =~ "curl failed (exit 22)"
      refute File.dir?(OtpDownloader.android_otp_dir("arm64-v8a"))
    end)
  end

  defp write_script(bin, name, content) do
    path = Path.join(bin, name)
    File.write!(path, content)
    File.chmod!(path, 0o755)
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)
end
