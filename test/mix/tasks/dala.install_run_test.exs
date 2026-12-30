defmodule Mix.Tasks.Dala.InstallRunTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    cwd = File.cwd!()
    dir = Path.join(System.tmp_dir!(), "dala_install_run_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.cd!(cwd)
      File.rm_rf!(dir)
    end)

    File.write!(Path.join(dir, "mix.exs"), """
    defmodule MyApp.MixProject do
      def project, do: [app: :my_app]
    end
    """)

    File.cd!(dir)
    %{dir: dir}
  end

  test "raises when no mix.exs is present" do
    dir = Path.join(System.tmp_dir!(), "dala_install_empty_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    File.cd!(dir)

    assert_raise Mix.Error, ~r/No mix.exs found/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Install.run([]) end)
    end
  end

  test "runs with existing dala.exs and writes placeholder icons", %{dir: dir} do
    File.write!(Path.join(dir, "dala.exs"), """
    import Config

    config :dala_dev, dala_dir: "/existing/dala"
    """)

    output = capture_io(fn -> Mix.Tasks.Dala.Install.run([]) end)
    assert output =~ "Dala project ready"
    assert output =~ "Android OTP skipped"
    assert File.exists?(Path.join(dir, "dala.exs"))
  end

  test "prompts for dala_dir when missing and writes dala.exs", %{dir: dir} do
    output = capture_io("/my/dala\n", fn -> Mix.Tasks.Dala.Install.run([]) end)
    assert output =~ "dala.exs configured"

    content = File.read!(Path.join(dir, "dala.exs"))
    assert content =~ "/my/dala"
  end

  test "raises when icon source does not exist", %{dir: dir} do
    File.write!(Path.join(dir, "dala.exs"), """
    import Config

    config :dala_dev, dala_dir: "/existing/dala"
    """)

    assert_raise Mix.Error, ~r/Source file not found/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Install.run(["--icon", "/no/such/icon.png"]) end)
    end
  end
end
