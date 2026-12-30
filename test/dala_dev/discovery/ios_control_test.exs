defmodule DalaDev.Discovery.IOS.ControlTest do
  use ExUnit.Case, async: true

  alias DalaDev.Discovery.IOS.Control

  defp recorder(return) do
    pid = self()

    fun = fn cmd, args, opts ->
      send(pid, {:cmd, cmd, args, opts})
      return
    end

    {fun,
     fn ->
       receive do
         {:cmd, cmd, args, opts} -> {cmd, args, opts}
       after
         0 -> nil
       end
     end}
  end

  defp collect_cmds do
    Stream.repeatedly(fn ->
      receive do
        {:cmd, cmd, args, opts} -> {cmd, args, opts}
      after
        0 -> nil
      end
    end)
    |> Enum.take_while(& &1)
  end

  test "launch_app/3 builds simctl launch with dist port and runtime dir env" do
    {exec, _next} = recorder({":ok\n", 0})

    assert {":ok\n", 0} =
             Control.launch_app("UDID-1", "com.example.app",
               dist_port: 9101,
               exec: exec
             )

    assert {cmd, args, opts} = collect_cmds() |> hd()
    assert cmd == "xcrun"
    assert args == ["simctl", "launch", "UDID-1", "com.example.app"]
    assert opts[:stderr_to_stdout] == true
    env = Map.new(opts[:env])
    assert env["SIMCTL_CHILD_DALA_DIST_PORT"] == "9101"
    assert env["SIMCTL_CHILD_DALA_SIM_RUNTIME_DIR"] != ""
  end

  test "terminate_app/3 builds simctl terminate command" do
    {exec, _} = recorder({"terminated\n", 0})

    assert {"terminated\n", 0} =
             Control.terminate_app("UDID-2", "com.example.app", exec: exec)

    assert [{"xcrun", ["simctl", "terminate", "UDID-2", "com.example.app"], opts}] =
             collect_cmds()

    assert opts[:stderr_to_stdout] == true
  end

  test "restart_app_physical/3 terminates other bundle apps then launches target" do
    # Return a process listing for devicectl device info processes, then success for others.
    processes = """
    101  /private/var/containers/Bundle/Application/AAA/Other.app/Other
    202  /private/var/containers/Bundle/Application/BBB/Target.app/Target
    303  /private/var/containers/Bundle/Application/CCC/Third.app/Third
    """

    pid = self()

    exec = fn cmd, args, opts ->
      send(pid, {:cmd, cmd, args, opts})

      cond do
        args == ["devicectl", "device", "info", "processes", "--device", "DEV-1"] ->
          {processes, 0}

        true ->
          {"ok", 0}
      end
    end

    assert {"ok", 0} = Control.restart_app_physical("DEV-1", "Target.app", exec: exec)

    cmds = collect_cmds()
    # first: process listing
    assert [
             {"xcrun", ["devicectl", "device", "info", "processes", "--device", "DEV-1"], _}
             | rest
           ] = cmds

    # should terminate pid 101 and 303 but not 202 (target)
    terminated_pids =
      rest
      |> Enum.filter(fn {_, args, _} ->
        Enum.take(args, 4) == ["devicectl", "device", "process", "terminate"]
      end)
      |> Enum.map(fn {_, args, _} -> Enum.at(args, 7) end)

    assert Enum.sort(terminated_pids) == ["101", "303"]

    # last command should be launch with --terminate-existing
    assert {_, launch_args, _} = List.last(cmds)

    assert launch_args == [
             "devicectl",
             "device",
             "process",
             "launch",
             "--device",
             "DEV-1",
             "--terminate-existing",
             "Target.app"
           ]
  end

  test "enable_accessibility/2 issues defaults write and notifyutil commands" do
    {exec, _} = recorder({"", 0})

    assert :ok = Control.enable_accessibility("SIM-1", exec: exec)

    cmds = collect_cmds()
    assert length(cmds) == 2

    assert {"xcrun",
            [
              "simctl",
              "spawn",
              "SIM-1",
              "defaults",
              "write",
              "com.apple.Accessibility",
              "VoiceOverTouchEnabled",
              "-bool",
              "YES"
            ], _} = Enum.at(cmds, 0)

    assert {"xcrun",
            [
              "simctl",
              "spawn",
              "SIM-1",
              "notifyutil",
              "-p",
              "com.apple.accessibility.voiceover.status.changed"
            ], _} = Enum.at(cmds, 1)
  end
end
