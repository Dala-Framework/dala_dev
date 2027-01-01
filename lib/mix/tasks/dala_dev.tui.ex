defmodule Mix.Tasks.DalaDev.Tui do
  @moduledoc """
  Launches the dala_dev Terminal UI dashboard.

  ## Usage

      mix dala_dev.tui

  This starts an interactive four-tab TUI where you can:
  - Browse discovered devices (Android/iOS) with node and connection info
  - Run `mix dala.*` tasks from the terminal
  - View deployment status and logs
  - Inspect remote nodes (version, screen info, memory, latency)
  - Access diagnostics and doctor output

  Press `?` inside the TUI for keyboard shortcuts, `q` to quit.

  ## Examples

      # Launch the TUI
      mix dala_dev.tui
  """

  use Mix.Task

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      hooks = Application.get_env(:dala_dev, :tui_task_hooks, %{})
      ensure_started = Map.get(hooks, :ensure_started, &Application.ensure_all_started/1)
      explore = Map.get(hooks, :explore, &DalaDev.Tui.explore/0)

      {:ok, _apps} = ensure_started.(:dala_dev)
      explore.()
    end
  end
end
