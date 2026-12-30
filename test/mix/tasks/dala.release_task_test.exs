defmodule Mix.Tasks.Dala.ReleaseTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :release_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :release_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :release_task_hooks)
    end)

    :ok
  end

  test "run/1 reports built ipa" do
    dir = Path.join(System.tmp_dir!(), "dala_release_task_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "ios"))
    ipa = Path.join(dir, "App.ipa")
    File.write!(ipa, "fake-ipa")
    File.cd!(dir)

    Application.put_env(:dala_dev, :release_task_hooks, %{
      os_type: fn -> {:unix, :darwin} end,
      compile: fn -> :ok end,
      build_ipa: fn -> {:ok, ipa} end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Release.run([]) end)
    assert output =~ "Release build complete"
    assert output =~ "IPA: #{ipa}"
  end

  test "run/1 raises on build error" do
    dir =
      Path.join(System.tmp_dir!(), "dala_release_task_err_#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(dir, "ios"))
    File.cd!(dir)

    Application.put_env(:dala_dev, :release_task_hooks, %{
      os_type: fn -> {:unix, :darwin} end,
      compile: fn -> :ok end,
      build_ipa: fn -> {:error, "boom"} end
    })

    assert_raise Mix.Error, ~r/boom/, fn -> Mix.Tasks.Dala.Release.run([]) end
  end

  test "run/1 raises on non-macos" do
    Application.put_env(:dala_dev, :release_task_hooks, %{os_type: fn -> {:unix, :linux} end})
    assert_raise Mix.Error, ~r/only supported on macOS/, fn -> Mix.Tasks.Dala.Release.run([]) end
  end
end
