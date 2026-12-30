defmodule DalaDev.FileTransfer.AndroidTest do
  use ExUnit.Case, async: false

  alias DalaDev.FileTransfer.Platform.Android
  alias DalaDev.Device

  setup do
    on_exit(fn ->
      Process.delete(:dala_android_transfer_adb)
      Process.delete(:dala_android_transfer_sys_cmd)
    end)

    :ok
  end

  test "push returns error when local path missing" do
    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:error, msg} = Android.push(device, "/nope", "remote.txt", [])
    assert msg =~ "local path does not exist"
  end

  test "push file succeeds with mocked adb" do
    tmp = Path.join(System.tmp_dir!(), "dala_and_push_#{System.unique_integer([:positive])}.txt")
    File.write!(tmp, "hello")
    on_exit(fn -> File.rm(tmp) end)

    Process.put(:dala_android_transfer_sys_cmd, fn _cmd, _args, _opts -> {"", 0} end)

    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      cmd = Enum.join(args, " ")

      cond do
        String.contains?(cmd, "which su") -> {:ok, ""}
        String.contains?(cmd, "ls ") -> {:ok, ""}
        true -> {:ok, ""}
      end
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, msg} = Android.push(device, tmp, "remote.txt", [])
    assert is_binary(msg)
  end

  test "ls returns entries with mocked adb" do
    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | _args], _opts ->
      {:ok, "file.txt\n"}
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, files} = Android.ls(device, ".")
    assert is_list(files)
  end

  test "push dir succeeds with mocked adb and tar" do
    dir = Path.join(System.tmp_dir!(), "dala_and_dir_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.txt"), "hello")
    on_exit(fn -> File.rm_rf(dir) end)

    Process.put(:dala_android_transfer_sys_cmd, fn "tar", _args, _opts -> {"", 0} end)

    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      _ = args
      {:ok, ""}
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, msg} = Android.push(device, dir, "mydir", [])
    assert msg =~ "pushed"
  end

  test "pull skips when local exists and on_conflict skip" do
    local =
      Path.join(System.tmp_dir!(), "dala_and_pull_#{System.unique_integer([:positive])}.txt")

    File.write!(local, "x")
    on_exit(fn -> File.rm(local) end)

    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      cmd = Enum.join(args, " ")

      cond do
        String.contains?(cmd, "which su") -> {:ok, ""}
        String.contains?(cmd, "test -d") -> {:error, "not dir"}
        true -> {:ok, ""}
      end
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, msg} = Android.pull(device, "remote.txt", local, on_conflict: :skip)
    assert msg =~ "skipped"
  end

  test "push file honors on_conflict skip and rename" do
    tmp = Path.join(System.tmp_dir!(), "dala_and_conf_#{System.unique_integer([:positive])}.txt")
    File.write!(tmp, "hello")
    on_exit(fn -> File.rm(tmp) end)

    Process.put(:dala_android_transfer_adb, fn _cmd, _args, _opts -> {:ok, ""} end)
    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}

    assert {:ok, "skipped (already exists)"} =
             Android.push(device, tmp, "remote.txt", on_conflict: :skip)

    assert {:ok, "saved as remote.txt." <> _} =
             Android.push(device, tmp, "remote.txt", on_conflict: :rename)
  end

  test "push dir with skip skips existing files" do
    dir = Path.join(System.tmp_dir!(), "dala_and_dir_skip_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.txt"), "hello")
    on_exit(fn -> File.rm_rf(dir) end)

    Process.put(:dala_android_transfer_sys_cmd, fn "tar", _args, _opts -> {"", 0} end)
    Process.put(:dala_android_transfer_adb, fn _cmd, _args, _opts -> {:ok, ""} end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, msg} = Android.push(device, dir, "mydir", on_conflict: :skip, progress: true)
    assert msg =~ "skipped"
  end

  test "push rooted path uses root commands" do
    tmp = Path.join(System.tmp_dir!(), "dala_and_root_#{System.unique_integer([:positive])}.txt")
    File.write!(tmp, "hello")
    on_exit(fn -> File.rm(tmp) end)

    Process.put(:dala_android_transfer_adb, fn
      "adb", ["-s", "S1", "root"], _opts -> {:ok, "already running as root"}
      _cmd, _args, _opts -> {:ok, ""}
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:ok, _msg} = Android.push(device, tmp, "remote.txt", [])
  end

  test "pull file success and failure paths" do
    local =
      Path.join(System.tmp_dir!(), "dala_and_pull_ok_#{System.unique_integer([:positive])}.txt")

    on_exit(fn -> File.rm(local) end)
    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}

    # dir_exists? must be false (error), then copy + pull succeed
    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      cmd = Enum.join(args, " ")

      cond do
        String.contains?(cmd, "test -d") -> {:error, "no"}
        true -> {:ok, ""}
      end
    end)

    assert {:ok, msg} = Android.pull(device, "remote.txt", local, [])
    assert msg =~ "pulled to"

    # copy fails -> file not found error
    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      cmd = Enum.join(args, " ")

      cond do
        String.contains?(cmd, "test -d") -> {:error, "no"}
        String.contains?(cmd, "cp ") -> {:error, "no such file"}
        true -> {:ok, ""}
      end
    end)

    assert {:error, msg2} = Android.pull(device, "missing.txt", local, [])
    assert msg2 =~ "file not found"
  end

  test "pull directory path with missing tar returns error" do
    local_dir =
      Path.join(System.tmp_dir!(), "dala_and_pulldir_#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf(local_dir) end)
    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}

    Process.put(:dala_android_transfer_adb, fn _cmd, _args, _opts -> {:ok, ""} end)

    assert {:error, msg} = Android.pull(device, "mydir", local_dir, progress: true)
    assert msg =~ "tar extract failed"
  end

  test "ls error path" do
    Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
      cmd = Enum.join(args, " ")
      if String.contains?(cmd, "ls -1"), do: {:error, "ls boom"}, else: {:ok, ""}
    end)

    device = %Device{platform: :android, name: "A", serial: "S1", status: :connected}
    assert {:error, msg} = Android.ls(device, ".")
    assert msg =~ "ls failed"
  end
end
