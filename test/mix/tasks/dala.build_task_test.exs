defmodule Mix.Tasks.Dala.BuildTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.Diagnostic
  alias DalaDev.NativeBuild.{Report, Result}

  setup do
    prev = Application.get_env(:dala_dev, :build_task_hooks)
    prev_quiet = DalaDev.Output.quiet?()
    prev_json = DalaDev.Output.json?()
    prev_verbose = DalaDev.Output.verbose?()

    on_exit(fn ->
      if prev == nil do
        Application.delete_env(:dala_dev, :build_task_hooks)
      else
        Application.put_env(:dala_dev, :build_task_hooks, prev)
      end

      DalaDev.Output.configure(quiet: prev_quiet, json: prev_json, verbose: prev_verbose)
    end)

    :ok
  end

  test "emits JSON build report and passes build-only options" do
    Application.put_env(:dala_dev, :build_task_hooks, %{
      preflight: fn _platforms -> [] end,
      prebuild: fn _platforms -> %{ok: true, status: :noop, items: [], errors: []} end,
      build: fn args ->
        send(self(), {:build_args, args})

        Report.new([
          Result.new(
            :android,
            :debug,
            :ok,
            :complete,
            Diagnostic.ok("build.android.artifact.ok", "Android debug APK built",
              data: %{artifact: "/tmp/app-debug.apk"}
            )
          )
        ])
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Build.run(["--android", "--json"])
      end)

    assert_received {:build_args, args}
    assert args.platforms == [:android]
    assert args.explicit_platforms == [:android]
    refute args.opts[:release]

    decoded = Jason.decode!(output)
    assert decoded["ok"] == true
    assert decoded["build"]["status"] == "ok"
    assert [%{"platform" => "android", "status" => "ok"}] = decoded["build"]["results"]
  end

  test "preflight error returns JSON failure and raises" do
    Application.put_env(:dala_dev, :build_task_hooks, %{
      preflight: fn _platforms ->
        [Diagnostic.error("doctor.tools.adb", "adb missing", remediation: ["install adb"])]
      end,
      prebuild: fn _platforms -> %{ok: true, status: :noop, items: [], errors: []} end,
      build: fn _args -> flunk("build must not run when preflight fails") end
    })

    {output, err} =
      capture_io_with_error(fn ->
        Mix.Tasks.Dala.Build.run(["--android", "--json"])
      end)

    decoded = Jason.decode!(output)
    assert decoded["ok"] == false
    assert decoded["exit_code"] == 1
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "doctor.tools.adb"))
    assert err =~ "Native build preflight failed"
  end

  test "--quiet suppresses non-error human output" do
    Application.put_env(:dala_dev, :build_task_hooks, %{
      preflight: fn _platforms -> [] end,
      prebuild: fn _platforms -> %{ok: true, status: :noop, items: [], errors: []} end,
      build: fn _args ->
        Report.new([
          Result.new(
            :android,
            :debug,
            :ok,
            :complete,
            Diagnostic.ok("build.android.artifact.ok", "Android debug APK built")
          )
        ])
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Build.run(["--android", "--quiet"])
      end)

    refute output =~ "==>"
    refute output =~ "Building native artifacts"
  end

  test "runs prebuild before preflight so auto-fixable missing artifact does not fail build" do
    parent = self()

    Application.put_env(:dala_dev, :build_task_hooks, %{
      prebuild: fn _platforms ->
        send(parent, :prebuild_ran)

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
        }
      end,
      preflight: fn _platforms ->
        send(parent, :preflight_ran)
        []
      end,
      build: fn _args ->
        send(parent, :build_ran)

        Report.new([
          Result.new(
            :android,
            :debug,
            :ok,
            :complete,
            Diagnostic.ok("build.android.artifact.ok", "Android debug APK built")
          )
        ])
      end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Build.run(["--android", "--json"]) end)
    decoded = Jason.decode!(output)
    assert decoded["ok"] == true
    assert_received :prebuild_ran
    assert_received :preflight_ran
    assert_received :build_ran
  end

  test "prebuild failure stops before preflight and build" do
    Application.put_env(:dala_dev, :build_task_hooks, %{
      prebuild: fn _platforms ->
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
        }
      end,
      preflight: fn _platforms -> flunk("preflight must not run when prebuild fails") end,
      build: fn _args -> flunk("build must not run when prebuild fails") end
    })

    {output, err} =
      capture_io_with_error(fn ->
        Mix.Tasks.Dala.Build.run(["--android", "--json"])
      end)

    decoded = Jason.decode!(output)
    assert decoded["ok"] == false
    assert decoded["prebuild"]["status"] == "error"
    assert err =~ "Native prebuild failed"
  end

  defp capture_io_with_error(fun) do
    output =
      capture_io(fn ->
        try do
          fun.()
          send(self(), {:error, nil})
        rescue
          e in Mix.Error -> send(self(), {:error, Exception.message(e)})
        end
      end)

    receive do
      {:error, err} -> {output, err}
    end
  end
end
