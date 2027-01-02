defmodule Mix.Tasks.Dala.InstallRunTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    cwd = File.cwd!()
    prev_hook = Application.get_env(:dala_dev, :install_task_hooks)
    dir = Path.join(System.tmp_dir!(), "dala_install_run_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.cd!(cwd)
      File.rm_rf!(dir)

      if prev_hook == nil,
        do: Application.delete_env(:dala_dev, :install_task_hooks),
        else: Application.put_env(:dala_dev, :install_task_hooks, prev_hook)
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

  test "runs native prebuild and reports prepared artifacts", %{dir: dir} do
    File.write!(Path.join(dir, "dala.exs"), """
    import Config

    config :dala_dev, dala_dir: "/existing/dala"
    """)

    Application.put_env(:dala_dev, :install_task_hooks, %{
      prebuild: fn _project_dir ->
        {:ok,
         %{
           ok: true,
           status: :ok,
           items: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :built,
               message: "Built missing Android Rust libraries",
               detail: nil,
               remediation: [],
               path: nil,
               issue: nil
             }
           ],
           errors: []
         }}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Install.run([]) end)
    assert output =~ "Built missing Android Rust libraries"
    assert output =~ "Dala project ready"
  end

  test "warns and continues when prebuild prerequisites are unavailable", %{dir: dir} do
    File.write!(Path.join(dir, "dala.exs"), """
    import Config

    config :dala_dev, dala_dir: "/existing/dala"
    """)

    Application.put_env(:dala_dev, :install_task_hooks, %{
      prebuild: fn _project_dir ->
        {:error,
         %{
           ok: false,
           status: :error,
           items: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :error,
               message: "Android NDK is missing; cannot build missing Dala Android Rust library",
               detail: nil,
               remediation: ["Install Android NDK"],
               path: nil,
               issue: %{kind: :missing_ndk}
             }
           ],
           errors: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :error,
               message: "Android NDK is missing; cannot build missing Dala Android Rust library",
               detail: nil,
               remediation: ["Install Android NDK"],
               path: nil,
               issue: %{kind: :missing_ndk}
             }
           ]
         }}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Install.run([]) end)
    assert output =~ "NDK"
    assert output =~ "mix dala.prebuild"
    assert output =~ "Dala project ready"
  end

  test "fails when prebuild build fails", %{dir: dir} do
    File.write!(Path.join(dir, "dala.exs"), """
    import Config

    config :dala_dev, dala_dir: "/existing/dala"
    """)

    Application.put_env(:dala_dev, :install_task_hooks, %{
      prebuild: fn _project_dir ->
        {:error,
         %{
           ok: false,
           status: :error,
           items: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :error,
               message:
                 "Failed to build Dala Android Rust library for arm64-v8a (aarch64-linux-android)",
               detail: "boom",
               remediation: ["Check logs"],
               path: nil,
               issue: %{kind: :rust_build_failed}
             }
           ],
           errors: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :error,
               message:
                 "Failed to build Dala Android Rust library for arm64-v8a (aarch64-linux-android)",
               detail: "boom",
               remediation: ["Check logs"],
               path: nil,
               issue: %{kind: :rust_build_failed}
             }
           ]
         }}
      end
    })

    assert_raise Mix.Error, ~r/Native prebuild failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Install.run([]) end)
    end
  end
end
