defmodule Mix.Tasks.Dala.IconTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  defmodule FakeGen do
    def generate_random(dir), do: File.write!(Path.join(dir, "icon_source.png"), "png")
    def generate_from_source(_src, _dir), do: :ok
    def generate_adaptive(_src, _dir, _opts), do: :ok
  end

  setup do
    prev = Application.get_env(:dala_dev, :icon_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :icon_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :icon_task_hooks)
    end)

    :ok
  end

  test "run/1 generates random icon" do
    dir = Path.join(System.tmp_dir!(), "dala_icon_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "mix.exs"), "defmodule X.MixProject, do: nil")
    File.cd!(dir)

    Application.put_env(:dala_dev, :icon_task_hooks, %{generator: FakeGen})
    output = capture_io(fn -> Mix.Tasks.Dala.Icon.run([]) end)
    assert output =~ "Icons written"
    assert File.exists?(Path.join(dir, "icon_source.png"))
  end

  test "run/1 rejects missing source" do
    dir = Path.join(System.tmp_dir!(), "dala_icon2_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "mix.exs"), "defmodule X.MixProject, do: nil")
    File.cd!(dir)
    Application.put_env(:dala_dev, :icon_task_hooks, %{generator: FakeGen})

    assert_raise Mix.Error, ~r/Source file not found/, fn ->
      Mix.Tasks.Dala.Icon.run(["--source", "nope.png"])
    end
  end
end
