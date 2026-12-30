defmodule DalaDev.FileTransfer.SimulatorTest do
  use ExUnit.Case, async: true

  alias DalaDev.FileTransfer.Platform.Simulator

  setup do
    base = Path.join(System.tmp_dir!(), "dala_sim_ft_#{System.unique_integer([:positive])}")
    docs = Path.join(base, "Documents")
    local = Path.join(base, "local")
    File.mkdir_p!(docs)
    File.mkdir_p!(local)
    device = %DalaDev.Device{platform: :ios, serial: "SIM-1", type: :simulator, status: :booted}
    %{docs: docs, local: local, device: device}
  end

  test "push file and pull file", %{docs: docs, local: local, device: device} do
    src = Path.join(local, "hello.txt")
    File.write!(src, "hi")

    assert {:ok, msg} = Simulator.push(device, src, "hello.txt", docs_dir: docs)
    assert msg =~ "pushed"
    assert File.read!(Path.join(docs, "hello.txt")) == "hi"

    dst = Path.join(local, "pulled.txt")
    assert {:ok, "pulled to " <> _} = Simulator.pull(device, "hello.txt", dst, docs_dir: docs)
    assert File.read!(dst) == "hi"
  end

  test "push respects skip/rename", %{docs: docs, local: local, device: device} do
    src = Path.join(local, "a.txt")
    File.write!(src, "new")
    remote = Path.join(docs, "a.txt")
    File.write!(remote, "old")

    assert {:ok, "skipped (already exists)"} =
             Simulator.push(device, src, "a.txt", docs_dir: docs, on_conflict: :skip)

    assert File.read!(remote) == "old"

    assert {:ok, msg} = Simulator.push(device, src, "a.txt", docs_dir: docs, on_conflict: :rename)
    assert msg =~ "saved as a.txt."
  end

  test "push_dir and pull_dir", %{docs: docs, local: local, device: device} do
    dir = Path.join(local, "mydir")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "one.txt"), "1")
    File.write!(Path.join(dir, "two.txt"), "2")

    assert {:ok, msg} = Simulator.push(device, dir, "mydir", docs_dir: docs)
    assert msg =~ "pushed directory"
    assert File.read!(Path.join([docs, "mydir", "one.txt"])) == "1"

    out = Path.join(local, "outdir")
    assert {:ok, msg2} = Simulator.pull(device, "mydir", out, docs_dir: docs)
    assert msg2 =~ "pulled directory"
    assert File.read!(Path.join(out, "two.txt")) == "2"
  end

  test "ls lists files and errors on missing dir", %{docs: docs, device: device} do
    File.write!(Path.join(docs, "x.txt"), "x")
    assert {:ok, files} = Simulator.ls(device, ".", docs_dir: docs)
    assert "x.txt" in files

    assert {:error, "directory not found: nope"} = Simulator.ls(device, "nope", docs_dir: docs)
  end

  test "pull errors when remote missing", %{docs: docs, local: local, device: device} do
    assert {:error, "file not found on device: missing.txt"} =
             Simulator.pull(device, "missing.txt", Path.join(local, "m.txt"), docs_dir: docs)
  end

  test "sync pushes, deletes, and dry-runs", %{docs: docs, local: local, device: device} do
    # local has a and b; remote has b and c
    File.write!(Path.join(local, "a.txt"), "A")
    File.write!(Path.join(local, "b.txt"), "B")
    File.write!(Path.join(docs, "b.txt"), "B")
    File.write!(Path.join(docs, "c.txt"), "C")

    assert {:ok, actions} = Simulator.sync(device, local, ".", docs_dir: docs, dry_run: true)
    assert {:push, "a.txt"} in actions
    refute Enum.any?(actions, fn {op, _} -> op == :delete end)

    assert {:ok, _} = Simulator.sync(device, local, ".", docs_dir: docs, delete: true)
    assert File.exists?(Path.join(docs, "a.txt"))
    refute File.exists?(Path.join(docs, "c.txt"))
  end
end
