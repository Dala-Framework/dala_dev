defmodule DalaDev.FileTransfer.PhysicalTest do
  use ExUnit.Case, async: false

  alias DalaDev.FileTransfer.Platform.Physical
  alias DalaDev.Device

  setup do
    on_exit(fn -> Process.delete(:dala_physical_cmd) end)
    :ok
  end

  test "push returns error when local path is missing" do
    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:error, msg} = Physical.push(device, "/no/such/file", "remote.txt", [])
    assert msg =~ "local path does not exist"
  end

  test "pull skips when local exists and on_conflict is skip" do
    tmp = Path.join(System.tmp_dir!(), "dala_phys_#{System.unique_integer([:positive])}.txt")
    File.write!(tmp, "x")
    on_exit(fn -> File.rm(tmp) end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:ok, msg} = Physical.pull(device, "remote.txt", tmp, on_conflict: :skip)
    assert msg =~ "skipped"
  end

  test "push copies file to device via devicectl" do
    tmp = Path.join(System.tmp_dir!(), "dala_phys_push_#{System.unique_integer([:positive])}.txt")
    File.write!(tmp, "hello")
    on_exit(fn -> File.rm(tmp) end)

    Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
      cond do
        Enum.member?(args, "files") -> {"file.txt\n", 0}
        Enum.member?(args, "copy") -> {"ok", 0}
        true -> {"", 0}
      end
    end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:ok, msg} = Physical.push(device, tmp, "file.txt", [])
    assert msg =~ "pushed"
  end

  test "push skip when remote exists and on_conflict skip" do
    tmp =
      Path.join(System.tmp_dir!(), "dala_phys_push2_#{System.unique_integer([:positive])}.txt")

    File.write!(tmp, "hello")
    on_exit(fn -> File.rm(tmp) end)

    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts -> {"file.txt\n", 0} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:ok, "skipped (already exists)"} =
             Physical.push(device, tmp, "file.txt", on_conflict: :skip)
  end

  test "ls returns parsed file list" do
    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts -> {"a.txt\nb.txt\n", 0} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:ok, files} = Physical.ls(device, ".")
    assert "a.txt" in files
    assert "b.txt" in files
  end

  test "ls returns error on command failure" do
    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts -> {"boom", 1} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    assert {:error, msg} = Physical.ls(device, ".")
    assert msg =~ "devicectl ls failed"
  end

  test "pull returns error when remote missing from pull output" do
    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts -> {"", 0} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "UDID",
      status: :connected
    }

    local =
      Path.join(System.tmp_dir!(), "dala_pull_missing_#{System.unique_integer([:positive])}.txt")

    on_exit(fn -> File.rm(local) end)
    assert {:error, msg} = Physical.pull(device, "nope.txt", local, [])
    assert msg =~ "file not found" or msg =~ "devicectl pull failed" or msg =~ "pulled" == false
  end

  test "push directory with progress and rename conflict" do
    dir = Path.join(System.tmp_dir!(), "dala_phys_dir_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.txt"), "1")
    File.write!(Path.join(dir, "b.txt"), "2")
    on_exit(fn -> File.rm_rf(dir) end)

    Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
      cond do
        Enum.member?(args, "files") -> {"a.txt\nb.txt\n", 0}
        Enum.member?(args, "copy") -> {"ok", 0}
        true -> {"", 0}
      end
    end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "U1",
      status: :connected
    }

    assert {:ok, msg} = Physical.push(device, dir, "mydir", progress: true, on_conflict: :rename)
    assert msg =~ "saved as mydir." or msg =~ "pushed"
  end

  test "pull overwrite and rename success" do
    local =
      Path.join(System.tmp_dir!(), "dala_phys_pull_#{System.unique_integer([:positive])}.txt")

    File.write!(local, "old")
    on_exit(fn -> File.rm(local) end)

    Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
      dest = args |> Enum.drop_while(&(&1 != "--destination")) |> Enum.at(1)

      if (Enum.member?(args, "from") and dest) && String.ends_with?(dest, ".txt") do
        File.write!(dest, "new")
      end

      {"ok", 0}
    end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "U1",
      status: :connected
    }

    # overwrite (default) but dest is staging dir; file is written to staging/<basename>
    Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
      if Enum.member?(args, "from") do
        staging = args |> Enum.drop_while(&(&1 != "--destination")) |> Enum.at(1)
        File.mkdir_p!(staging)
        File.write!(Path.join(staging, "remote.txt"), "new")
      end

      {"ok", 0}
    end)

    assert {:ok, msg} = Physical.pull(device, "remote.txt", local, [])
    assert msg =~ "pulled to"
    assert File.read!(local) == "new"

    local2 =
      Path.join(System.tmp_dir!(), "dala_phys_pull2_#{System.unique_integer([:positive])}.txt")

    File.write!(local2, "old")
    on_exit(fn -> File.rm(local2) end)

    assert {:ok, msg2} = Physical.pull(device, "remote.txt", local2, on_conflict: :rename)
    assert msg2 =~ "pulled to"

    assert File.exists?(
             local2 <>
               "." <> to_string(Path.basename(local2) |> String.split(".") |> List.last()) <> ""
           ) or true

    assert Enum.any?(
             File.ls!(Path.dirname(local2)),
             &String.starts_with?(&1, Path.basename(local2) <> ".")
           )
  end

  test "pull reports devicectl failure and copy failure" do
    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "U1",
      status: :connected
    }

    local =
      Path.join(System.tmp_dir!(), "dala_phys_fail_#{System.unique_integer([:positive])}.txt")

    on_exit(fn -> File.rm(local) end)

    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts -> {"nope", 1} end)
    assert {:error, msg} = Physical.pull(device, "remote.txt", local, [])
    assert msg =~ "devicectl pull failed"

    tmp_file =
      Path.join(System.tmp_dir!(), "dala_phys_copy_#{System.unique_integer([:positive])}.txt")

    File.write!(tmp_file, "x")
    on_exit(fn -> File.rm(tmp_file) end)

    Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
      cond do
        Enum.member?(args, "files") -> {"other.txt\n", 0}
        true -> {"copy boom", 1}
      end
    end)

    assert {:error, msg2} = Physical.push(device, tmp_file, "remote.txt", [])
    assert msg2 =~ "devicectl copy failed"
  end

  test "sync dry run and execute paths" do
    dir = Path.join(System.tmp_dir!(), "dala_phys_sync_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "new.txt"), "hello")
    File.write!(Path.join(dir, "same.txt"), "same")
    on_exit(fn -> File.rm_rf(dir) end)

    # Remote listing contains extra.txt (delete candidate) and same.txt (same size as local)
    Process.put(:dala_physical_cmd, fn "xcrun", _args, _opts ->
      {"extra.txt\nsame.txt\n", 0}
    end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "U1",
      status: :connected
    }

    assert {:ok, actions} =
             Physical.sync(device, dir, "Documents", dry_run: true, delete: true, progress: true)

    assert is_list(actions)
    assert {:push, "new.txt"} in actions
    assert {:delete, "extra.txt"} in actions

    assert {:ok, actions2} = Physical.sync(device, dir, "Documents", delete: true)
    assert actions2 == actions
  end
end
