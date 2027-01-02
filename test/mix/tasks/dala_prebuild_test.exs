defmodule Mix.Tasks.Dala.PrebuildTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :prebuild_task_hooks)
    on_exit(fn -> Application.put_env(:dala_dev, :prebuild_task_hooks, prev) end)
    :ok
  end

  test "reports success for no-op prebuild" do
    Application.put_env(:dala_dev, :prebuild_task_hooks, %{
      run: fn _project_dir, [:android] ->
        {:ok,
         %{
           ok: true,
           status: :noop,
           items: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :ok,
               message: "Android Rust libraries are up to date",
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

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Prebuild.run(["--android"])
      end)

    assert output =~ "Android Rust libraries are up to date"
  end

  test "reports built artifacts" do
    Application.put_env(:dala_dev, :prebuild_task_hooks, %{
      run: fn _project_dir, [:android] ->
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
               detail: "arm64-v8a (aarch64-linux-android)",
               remediation: [],
               path: nil,
               issue: nil
             }
           ],
           errors: []
         }}
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Prebuild.run(["--android"]) end)
    assert output =~ "Built missing Android Rust libraries"
  end

  test "raises on prebuild failure" do
    Application.put_env(:dala_dev, :prebuild_task_hooks, %{
      run: fn _project_dir, [:android] ->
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

    assert_raise Mix.Error, ~r/Native prebuild failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Prebuild.run(["--android"]) end)
    end
  end

  test "emits json output" do
    Application.put_env(:dala_dev, :prebuild_task_hooks, %{
      run: fn _project_dir, [:android] ->
        {:ok,
         %{
           ok: true,
           status: :noop,
           items: [
             %{
               platform: :android,
               kind: :android_rust,
               status: :ok,
               message: "ok",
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

    output = capture_io(fn -> Mix.Tasks.Dala.Prebuild.run(["--android", "--json"]) end)
    decoded = Jason.decode!(output)
    assert decoded["ok"] == true
    assert decoded["status"] == "noop"
  end
end
