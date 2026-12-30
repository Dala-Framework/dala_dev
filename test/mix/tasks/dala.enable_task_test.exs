defmodule Mix.Tasks.Dala.EnableTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :enable_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :enable_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :enable_task_hooks)
    end)

    :ok
  end

  test "run/1 enables requested features" do
    dir = Path.join(System.tmp_dir!(), "dala_enable_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    File.write!(
      Path.join(dir, "mix.exs"),
      "defmodule MyApp.MixProject do\n  def project, do: [app: :my_app]\nend\n"
    )

    File.cd!(dir)
    parent = self()

    Application.put_env(:dala_dev, :enable_task_hooks, %{
      enable: fn feature, _dir, app -> send(parent, {:enabled, feature, app}) end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Enable.run(["camera", "location"]) end)
    assert output =~ "Enabling"
    assert_receive {:enabled, "camera", "my_app"}
    assert_receive {:enabled, "location", "my_app"}
  end

  test "run/1 rejects unknown feature" do
    dir = Path.join(System.tmp_dir!(), "dala_enable_bad_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    File.write!(
      Path.join(dir, "mix.exs"),
      "defmodule MyApp.MixProject do\n  def project, do: [app: :my_app]\nend\n"
    )

    File.cd!(dir)

    assert_raise Mix.Error, ~r/Unknown feature/, fn -> Mix.Tasks.Dala.Enable.run(["nope"]) end
  end
end
