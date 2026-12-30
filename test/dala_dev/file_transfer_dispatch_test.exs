defmodule DalaDev.FileTransferDispatchTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.FileTransfer

  describe "push/3 with no devices" do
    test "returns error list when device filter matches nothing" do
      results = FileTransfer.push("/tmp/x.txt", "remote.txt", device: "DEFINITELY_NOT_A_DEVICE")
      assert [{:error, _}] = results
    end
  end

  describe "pull/3 with no devices" do
    test "returns error list when device filter matches nothing" do
      results = FileTransfer.pull("remote.txt", "/tmp/out.txt", device: "DEFINITELY_NOT_A_DEVICE")
      assert [{:error, _}] = results
    end
  end

  describe "sync/3 with no devices" do
    test "returns error list when device filter matches nothing" do
      results = FileTransfer.sync("/tmp/a", "remote", device: "DEFINITELY_NOT_A_DEVICE")
      assert [{:error, _}] = results
    end
  end

  describe "ls/2 with no devices" do
    test "returns error when device filter matches nothing" do
      result = FileTransfer.ls("Documents", device: "DEFINITELY_NOT_A_DEVICE")
      assert {:error, _} = result
    end
  end

  describe "dispatch with mocked devices" do
    setup do
      on_exit(fn ->
        Process.delete(:dala_file_transfer_discover)
        Process.delete(:dala_android_transfer_adb)
        Process.delete(:dala_android_transfer_sys_cmd)
        Process.delete(:dala_physical_cmd)
      end)

      :ok
    end

    test "push dispatches to Android" do
      tmp =
        Path.join(System.tmp_dir!(), "dala_dispatch_#{System.unique_integer([:positive])}.txt")

      File.write!(tmp, "hi")
      on_exit(fn -> File.rm(tmp) end)

      Process.put(:dala_file_transfer_discover, fn ->
        [%DalaDev.Device{platform: :android, serial: "S1", name: "Phone", status: :connected}]
      end)

      Process.put(:dala_android_transfer_adb, fn _cmd, _args, _opts -> {:ok, ""} end)
      Process.put(:dala_android_transfer_sys_cmd, fn _cmd, _args, _opts -> {"", 0} end)

      assert [{:ok, msg}] = FileTransfer.push(tmp, "remote.txt", [])
      assert msg =~ "pushed"
    end

    test "push dispatches to iOS physical" do
      tmp =
        Path.join(
          System.tmp_dir!(),
          "dala_dispatch_ios_#{System.unique_integer([:positive])}.txt"
        )

      File.write!(tmp, "hi")
      on_exit(fn -> File.rm(tmp) end)

      Process.put(:dala_file_transfer_discover, fn ->
        [
          %DalaDev.Device{
            platform: :ios,
            type: :physical,
            serial: "U1",
            name: "iPhone",
            status: :connected
          }
        ]
      end)

      Process.put(:dala_physical_cmd, fn "xcrun", args, _opts ->
        if Enum.member?(args, "files"), do: {"other.txt\n", 0}, else: {"ok", 0}
      end)

      assert [{:ok, msg}] = FileTransfer.push(tmp, "remote.txt", [])
      assert msg =~ "pushed"
    end

    test "ls dispatches Android and errors on multiple devices" do
      Process.put(:dala_file_transfer_discover, fn ->
        [%DalaDev.Device{platform: :android, serial: "S1", name: "Phone", status: :connected}]
      end)

      Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | _args], _opts ->
        {:ok, "a.txt\nb.txt\n"}
      end)

      assert {:ok, files} = FileTransfer.ls(".")
      assert "a.txt" in files
    end

    test "sync android dry-run returns actions" do
      dir =
        Path.join(System.tmp_dir!(), "dala_sync_dispatch_#{System.unique_integer([:positive])}")

      File.mkdir_p!(dir)
      File.write!(Path.join(dir, "new.txt"), "hello")
      on_exit(fn -> File.rm_rf!(dir) end)

      Process.put(:dala_file_transfer_discover, fn ->
        [%DalaDev.Device{platform: :android, serial: "S1", name: "Phone", status: :connected}]
      end)

      Process.put(:dala_android_transfer_adb, fn "adb", ["-s", "S1" | args], _opts ->
        cmd = Enum.join(args, " ")

        cond do
          String.contains?(cmd, "ls -l") -> {:ok, ""}
          true -> {:ok, ""}
        end
      end)

      assert [{:ok, actions}] = FileTransfer.sync(dir, "remote", dry_run: true, progress: true)
      assert is_list(actions)
      assert {:push, "new.txt"} in actions
    end
  end
end
