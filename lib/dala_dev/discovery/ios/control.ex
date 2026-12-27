defmodule DalaDev.Discovery.IOS.Control do
  @moduledoc false

  @spec launch_app(String.t(), String.t(), keyword()) :: {String.t(), non_neg_integer()}
  def launch_app(udid, bundle_id, opts \\ []) do
    dist_port = Keyword.get(opts, :dist_port, 9100)
    runtime_dir = DalaDev.Paths.sim_runtime_dir()
    exec = Keyword.get(opts, :exec, &System.cmd/3)

    exec.("xcrun", ["simctl", "launch", udid, bundle_id],
      stderr_to_stdout: true,
      env: [
        {"SIMCTL_CHILD_DALA_DIST_PORT", to_string(dist_port)},
        {"SIMCTL_CHILD_DALA_SIM_RUNTIME_DIR", runtime_dir}
      ]
    )
  end

  @spec terminate_app(String.t(), String.t(), keyword()) :: {String.t(), non_neg_integer()}
  def terminate_app(udid, bundle_id, opts \\ []) do
    exec = Keyword.get(opts, :exec, &System.cmd/3)
    exec.("xcrun", ["simctl", "terminate", udid, bundle_id], stderr_to_stdout: true)
  end

  @spec restart_app_physical(String.t(), String.t(), keyword()) :: {String.t(), non_neg_integer()}
  def restart_app_physical(udid, bundle_id, opts \\ []) do
    exec = Keyword.get(opts, :exec, &System.cmd/3)
    kill_other_user_apps_physical(udid, bundle_id, exec)

    exec.(
      "xcrun",
      [
        "devicectl",
        "device",
        "process",
        "launch",
        "--device",
        udid,
        "--terminate-existing",
        bundle_id
      ],
      stderr_to_stdout: true
    )
  end

  @spec enable_accessibility(String.t(), keyword()) :: :ok
  def enable_accessibility(udid, opts \\ []) do
    exec = Keyword.get(opts, :exec, &System.cmd/3)

    exec.(
      "xcrun",
      [
        "simctl",
        "spawn",
        udid,
        "defaults",
        "write",
        "com.apple.Accessibility",
        "VoiceOverTouchEnabled",
        "-bool",
        "YES"
      ],
      stderr_to_stdout: true
    )

    exec.(
      "xcrun",
      [
        "simctl",
        "spawn",
        udid,
        "notifyutil",
        "-p",
        "com.apple.accessibility.voiceover.status.changed"
      ],
      stderr_to_stdout: true
    )

    :ok
  end

  defp kill_other_user_apps_physical(udid, except_bundle, exec) do
    {out, 0} =
      exec.("xcrun", ["devicectl", "device", "info", "processes", "--device", udid],
        stderr_to_stdout: true
      )

    out
    |> String.split("\n")
    |> Enum.flat_map(fn line ->
      case Regex.run(Regex.compile!("^\\s*(\\d+)\\s+(.+Bundle/Application/.+\\.app/.+)$"), line) do
        [_, pid_str, path] ->
          if String.contains?(path, except_bundle), do: [], else: [String.to_integer(pid_str)]

        _ ->
          []
      end
    end)
    |> Enum.each(fn pid ->
      exec.(
        "xcrun",
        [
          "devicectl",
          "device",
          "process",
          "terminate",
          "--device",
          udid,
          "--pid",
          to_string(pid),
          "--kill"
        ],
        stderr_to_stdout: true
      )
    end)

    :ok
  rescue
    _ -> :ok
  end
end
