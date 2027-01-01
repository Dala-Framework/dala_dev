defmodule Mix.Tasks.Dala.DeployPrepareFailureTest do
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

  test "native deploy reports structured deps.get failure and stops before build" do
    Application.put_env(:dala_dev, :deploy_task_hooks, %{
      preflight: fn _platforms, _native -> [] end,
      deps_get: fn ->
        {:error,
         Diagnostic.error("deploy.prepare.deps_get", "mix deps.get failed",
           detail: "network error",
           remediation: ["Run `mix deps.get` manually to inspect the dependency error."],
           data: %{command: "mix deps.get", exit_code: 1}
         )}
      end
    })

    {output, err} =
      capture_io(fn ->
        try do
          Mix.Tasks.Dala.Deploy.run(["--native", "--android", "--json"])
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

    decoded = Jason.decode!(output)
    assert decoded["ok"] == false
    assert Enum.any?(decoded["diagnostics"], &(&1["id"] == "deploy.prepare.deps_get"))
    assert err =~ "Dependency fetch failed"
  end
end
