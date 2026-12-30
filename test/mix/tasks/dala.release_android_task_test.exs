defmodule Mix.Tasks.Dala.ReleaseAndroidTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :release_android_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :release_android_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :release_android_task_hooks)
    end)

    :ok
  end

  test "format_size/1 delegates to compact formatter" do
    assert Mix.Tasks.Dala.Release.Android.format_size(1536) == "1.5K"
  end

  test "run/1 builds and reports aab" do
    dir = Path.join(System.tmp_dir!(), "dala_rel_android_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "android"))
    aab = Path.join(dir, "app-release.aab")
    File.write!(aab, "fake")
    File.cd!(dir)

    Application.put_env(:dala_dev, :release_android_task_hooks, %{
      compile: fn -> :ok end,
      build_all: fn [platforms: [:android], release: true] -> true end,
      aab_path: aab
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Release.Android.run([]) end)
    assert output =~ "Release build complete"
    assert output =~ "AAB:"
  end

  test "run/1 raises when build fails" do
    dir =
      Path.join(System.tmp_dir!(), "dala_rel_android_fail_#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(dir, "android"))
    File.cd!(dir)

    Application.put_env(:dala_dev, :release_android_task_hooks, %{
      compile: fn -> :ok end,
      build_all: fn _ -> false end
    })

    assert_raise Mix.Error, ~r/Android release build failed/, fn ->
      Mix.Tasks.Dala.Release.Android.run([])
    end
  end
end
