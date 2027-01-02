defmodule Mix.Tasks.Dala.Push do
  use Mix.Task

  @shortdoc "Compile and hot-push changed modules to running dala devices"

  @moduledoc """
  Compiles the project and hot-pushes updated BEAM modules to all running
  Android and iOS devices — no app restart.

  The apps must already be running (start them with `mix dala.connect` or
  `mix dala.deploy` first). Modules are loaded into the live BEAM in place,
  equivalent to calling `nl(Module)` in IEx for each changed module.

  ## Options
    --all        Push all modules, not just those changed since last compile
    --cookie     Erlang cookie (default: dala_secret)
    --device     Target specific device by ID

  ## Examples
      mix dala.push
      mix dala.push --all
      mix dala.push --cookie my_cookie
      mix dala.push --device 5554
      mix dala.push --device R5CW3089HVB
  """

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      DalaDev.CLI.configure_output([])

      {opts, _, _} =
        DalaDev.CLI.parse(args,
          switches: [all: :boolean, cookie: :string, device: :string],
          aliases: [c: :cookie, d: :device]
        )

      push_all = Keyword.get(opts, :all, false)
      cookie = opts |> Keyword.get(:cookie, "dala_secret") |> String.to_atom()
      device_id = Keyword.get(opts, :device, nil)

      DalaDev.Output.info("")
      hooks = Application.get_env(:dala_dev, :push_task_hooks, %{})
      snapshot_beams = Map.get(hooks, :snapshot_beams, &DalaDev.HotPush.snapshot_beams/0)
      compile = Map.get(hooks, :compile, fn -> Mix.Task.run("compile") end)
      connect = Map.get(hooks, :connect, &DalaDev.HotPush.connect/1)

      snapshot = snapshot_beams.()
      compile.()

      DalaDev.Output.step("Connecting to devices")
      nodes = connect.(cookie: cookie, device: device_id)

      if nodes == [] do
        DalaDev.Output.warn("No running nodes found.")
        DalaDev.Output.hint("Start apps first: mix dala.connect")
      else
        DalaDev.Output.info(
          "Targets (#{length(nodes)}): #{Enum.map_join(nodes, ", ", &to_string/1)}"
        )

        DalaDev.Output.step("Pushing modules")

        {pushed, failed, modules} =
          if push_all do
            push_all_fn = Map.get(hooks, :push_all, &DalaDev.HotPush.push_all/1)
            {pushed, failed} = push_all_fn.(nodes)
            {pushed, failed, []}
          else
            push_changed =
              Map.get(hooks, :push_changed_detailed, &DalaDev.HotPush.push_changed_detailed/2)

            push_changed.(nodes, snapshot)
          end

        if pushed == 0 and failed == [] do
          DalaDev.Output.warn("Nothing changed.")
        else
          if pushed > 0 do
            names =
              if modules == [], do: "", else: " (#{Enum.map_join(modules, ", ", &inspect/1)})"

            DalaDev.Output.success(
              "#{pushed} module(s) pushed to #{length(nodes)} target(s)#{names}"
            )
          end

          Enum.each(failed, fn {mod, reason} ->
            DalaDev.Output.error("#{mod}: #{inspect(reason)}")
          end)

          recovery = Map.get(hooks, :recovery_guidance, &DalaDev.HotPush.recovery_guidance/1)
          Enum.each(recovery.(failed), &DalaDev.Output.hint/1)
        end
      end
    end
  end
end
