defmodule Mix.Tasks.Dala.DeployPreflightOverrideTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.Diagnostic

  setup do
    prev = Application.get_env(:dala_dev, :deploy_task_hooks)
    prev_quiet = DalaDev.Output.quiet?()
    prev_json = DalaDev.Output.json?()
    prev_verbose = DalaDev.Output.verbose?()

    on_exit(fn ->
      if prev == nil do
        Application.delete_env(:dala_dev, :deploy_task_hooks)
      else
        Application.put_env(:dala_dev, :deploy_task_hooks, prev)
      end

      DalaDev.Output.configure(quiet: prev_quiet, json: prev_json, verbose: prev_verbose)
    end)

    :ok
  end

  test "default aborts on preflight error before deps/build" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      prebuild: fn _platforms ->
        %{ok: true, status: :noop, items: [], errors: []}
      end,
      preflight: fn _platforms, _native ->
        [
          Diagnostic.error("deploy.preflight.test", "Missing fake toolchain",
            remediation: ["Install fake toolchain"]
          )
        ]
      end,
      deps_get: fn -> flunk("deps.get must not run when preflight fails") end
    })

    {output, err} =
      capture_deploy(["--native", "--android", "--json"])

    decoded = Jason.decode!(output)
    assert decoded["ok"] == false
    assert decoded["preflight_overridden"] == false
    assert Enum.any?(decoded["preflight"], &(&1["id"] == "deploy.preflight.test"))
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "deploy.preflight.test"))
    assert err =~ "Preflight failed"
  end

  test "--skip-preflight continues past preflight error and preserves diagnostics" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      prebuild: fn _platforms ->
        %{ok: true, status: :noop, items: [], errors: []}
      end,
      preflight: fn _platforms, _native ->
        [
          Diagnostic.error("deploy.preflight.test", "Missing fake toolchain",
            remediation: ["Install fake toolchain"]
          )
        ]
      end,
      deps_get: fn ->
        send(self(), :deps_get_reached)

        {:error,
         Diagnostic.error("deploy.prepare.deps_get", "mix deps.get failed",
           detail: "stopped after preflight override",
           remediation: ["noop"]
         )}
      end
    })

    {output, err} =
      capture_deploy(["--native", "--android", "--json", "--skip-preflight"])

    decoded = Jason.decode!(output)
    assert_received :deps_get_reached
    assert decoded["ok"] == false
    assert decoded["preflight_overridden"] == true
    assert Enum.any?(decoded["preflight"], &(&1["id"] == "deploy.preflight.test"))
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "deploy.preflight.test"))
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "deploy.prepare.deps_get"))
    assert err =~ "Dependency fetch failed"
    refute err =~ "Preflight failed"
  end

  test "dry-run json marks overridden preflight and does not fail on preflight errors alone" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      preflight: fn _platforms, _native ->
        [
          Diagnostic.error("deploy.preflight.test", "Missing fake toolchain",
            remediation: ["Install fake toolchain"]
          )
        ]
      end,
      discover_devices: fn _platforms, _device -> [] end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Deploy.run([
          "--dry-run",
          "--native",
          "--android",
          "--json",
          "--skip-preflight"
        ])
      end)

    decoded = Jason.decode!(output)
    assert decoded["dry_run"] == true
    assert decoded["ok"] == true
    assert decoded["status"] == "ok"
    assert decoded["exit_code"] == 0
    assert decoded["preflight_overridden"] == true
    assert Enum.any?(decoded["preflight"], &(&1["id"] == "deploy.preflight.test"))
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "deploy.preflight.test"))
  end

  test "dry-run json without override still reports preflight error" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      preflight: fn _platforms, _native ->
        [
          Diagnostic.error("deploy.preflight.test", "Missing fake toolchain",
            remediation: ["Install fake toolchain"]
          )
        ]
      end,
      discover_devices: fn _platforms, _device -> [] end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Deploy.run(["--dry-run", "--native", "--android", "--json"])
      end)

    decoded = Jason.decode!(output)
    assert decoded["dry_run"] == true
    assert decoded["ok"] == false
    assert decoded["status"] == "error"
    assert decoded["exit_code"] == 1
    assert decoded["preflight_overridden"] == false
    assert Enum.any?(decoded["preflight"], &(&1["id"] == "deploy.preflight.test"))
  end

  defp capture_deploy(args) do
    capture_io(fn ->
      try do
        Mix.Tasks.Dala.Deploy.run(args)
        send(self(), {:err, nil})
      rescue
        e in Mix.Error -> send(self(), {:err, Exception.message(e)})
      end
    end)
    |> then(fn out ->
      receive do
        {:err, err} -> {out, err}
      end
    end)
  end
end
