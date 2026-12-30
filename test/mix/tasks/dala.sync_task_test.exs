defmodule Mix.Tasks.Dala.SyncTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :sync_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :sync_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :sync_task_hooks)
    end)

    :ok
  end

  test "run/1 syncs directory via injected hook" do
    dir = Path.join(System.tmp_dir!(), "dala_sync_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    parent = self()

    Application.put_env(:dala_dev, :sync_task_hooks, %{
      sync: fn local, remote, opts ->
        send(parent, {:sync, local, remote, opts})
        [{:ok, []}]
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Sync.run([
          dir,
          "remote",
          "--device",
          "D1",
          "--delete",
          "--dry-run",
          "--progress"
        ])
      end)

    assert output =~ "Synced 1 device(s)"
    assert_receive {:sync, ^dir, "remote", opts}
    assert opts[:device] == "D1"
    assert opts[:delete] == true
    assert opts[:dry_run] == true
    assert opts[:progress] == true
  end

  test "run/1 raises on bad args" do
    assert_raise Mix.Error, ~r/Usage: mix dala.sync/, fn -> Mix.Tasks.Dala.Sync.run([]) end
  end
end
