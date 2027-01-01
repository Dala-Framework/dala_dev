defmodule Mix.Tasks.Dala.DeployDryRunTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  describe "run/1 --dry-run" do
    test "prints what would be deployed without deploying" do
      output =
        capture_io(fn ->
          Mix.Tasks.Dala.Deploy.run(["--dry-run", "--no-native"])
        end)

      assert output =~ "Dry run"
      # Either devices found or a warning — both are valid dry-run outcomes
      assert output =~ "would deploy to" or output =~ "No devices"
    end

    test "dry run with device filter prints filter result" do
      output =
        capture_io(fn ->
          Mix.Tasks.Dala.Deploy.run(["--dry-run", "--device", "NOT_A_DEVICE"])
        end)

      assert output =~ "Dry run"
    end
  end

  describe "run/1 --quiet suppresses info output" do
    test "quiet mode runs without step headers" do
      output =
        capture_io(fn ->
          Mix.Tasks.Dala.Deploy.run(["--dry-run", "--quiet"])
        end)

      refute output =~ "==>"
    end
  end

  test "dry-run json includes staged native plan" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      preflight: fn _platforms, _native -> [] end,
      discover_devices: fn _platforms, _device -> [] end
    })

    on_exit(fn -> Application.delete_env(:dala_dev, :deploy_task_hooks) end)

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Deploy.run(["--dry-run", "--native", "--android", "--json"])
      end)

    decoded = Jason.decode!(output)
    assert decoded["dry_run"] == true
    assert decoded["native_build_plan"]["enabled"] == true
    assert Enum.any?(decoded["stages"], &(&1["name"] == "build"))
    assert Enum.any?(decoded["stages"], &(&1["name"] == "install"))
    assert Enum.any?(decoded["stages"], &(&1["name"] == "deploy"))
  end

  test "native deploy runs prebuild and stops on prebuild failure" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      prebuild: fn _platforms ->
        send(self(), :prebuild_ran)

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
      preflight: fn _platforms, _native -> flunk("preflight must not run when prebuild fails") end
    })

    on_exit(fn -> Application.delete_env(:dala_dev, :deploy_task_hooks) end)

    assert_raise Mix.Error, ~r/Native prebuild failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Deploy.run(["--native", "--android", "--no-restart"]) end)
    end

    assert_received :prebuild_ran
  end
end
