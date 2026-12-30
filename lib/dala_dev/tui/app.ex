defmodule DalaDev.Tui.App do
  @moduledoc """
  Main TUI application using `ExRatatui.App` behaviour.

  Renders the two-panel layout and delegates key handling to `DalaDev.Tui.State`.
  """

  use ExRatatui.App

  alias DalaDev.Tui.{Input, OutputBuffer, Runner, State, Tasks}
  alias DalaDev.Tui.Theme
  alias DalaDev.Tui.Views.{DetailPanel, HelpOverlay, NavPanel, StatusBar}
  alias ExRatatui.Layout
  alias ExRatatui.Layout.Rect
  alias ExRatatui.Widgets.{Block, Clear, Paragraph}

  @impl true
  def mount(opts) do
    test_mode = Keyword.get(opts, :test_mode, nil)
    name = Keyword.get(opts, :name, nil)

    state =
      case Keyword.get(opts, :state) do
        %State{} = s -> s
        _ -> build_initial_state(opts)
      end

    state = %{
      state
      | width: elem(test_mode || {120, 40}, 0),
        height: elem(test_mode || {120, 40}, 1)
    }

    state_data = %{
      state: state,
      test_mode: test_mode,
      name: name,
      runner: Keyword.get(opts, :runner, Runner),
      jobs: %{},
      opts: opts
    }

    # Non-blocking initial refresh unless tests injected full state.
    if Keyword.has_key?(opts, :state) do
      {:ok, state_data}
    else
      {state, effects} = State.handle_action(state, :refresh)
      state_data = dispatch_effects(%{state_data | state: state}, effects)
      {:ok, state_data}
    end
  end

  defp build_initial_state(_opts) do
    tasks = Tasks.list()
    State.new([], tasks, [])
  end

  @impl true
  def render(%{state: state, test_mode: _test_mode} = _state_data, frame) do
    area = %Rect{x: 0, y: 0, width: frame.width, height: frame.height}
    state = %{state | width: frame.width, height: frame.height}

    widgets =
      if state.show_help or match?(%{kind: :help}, state.modal) do
        render_dashboard(state, area) ++ HelpOverlay.render(area)
      else
        render_dashboard(state, area) ++ render_modal(state, area)
      end

    widgets
  end

  @impl true
  def handle_event(%ExRatatui.Event.Key{code: "q", kind: "press"}, %{state: state} = state_data) do
    if state.modal == nil and not state.show_help do
      state_data = shutdown_jobs(state_data)
      {:stop, state_data}
    else
      handle_input(state_data, %ExRatatui.Event.Key{code: "q", kind: "press"})
    end
  end

  def handle_event(%ExRatatui.Event.Key{code: "c", kind: "press", modifiers: mods}, state_data) do
    if "ctrl" in (mods || []) do
      state_data = shutdown_jobs(state_data)
      {:stop, state_data}
    else
      handle_input(state_data, %ExRatatui.Event.Key{code: "c", kind: "press", modifiers: mods})
    end
  end

  def handle_event(event, state_data) do
    handle_input(state_data, event)
  end

  defp handle_input(%{state: state} = state_data, event) do
    action =
      case state.modal do
        %{kind: :prompt} -> normalize_prompt_event(event)
        %{kind: :confirm} -> normalize_confirm_event(event)
        %{kind: :help} -> normalize_help_event(event)
        _ -> Input.normalize(event)
      end

    case action do
      :ignore ->
        {:noreply, state_data}

      :quit ->
        if state.modal == nil and not state.show_help do
          {:stop, shutdown_jobs(state_data)}
        else
          {:noreply, state_data}
        end

      _ ->
        {new_state, effects} = State.handle_action(state, action)
        state_data = %{state_data | state: new_state}
        state_data = dispatch_effects(state_data, effects)

        if :quit in effects do
          {:stop, shutdown_jobs(state_data)}
        else
          {:noreply, state_data}
        end
    end
  end

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "esc", kind: kind})
       when kind in ["press", "repeat"], do: :back

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "enter", kind: kind})
       when kind in ["press", "repeat"], do: :enter

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "backspace", kind: kind})
       when kind in ["press", "repeat"], do: :delete_backward

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "delete", kind: kind})
       when kind in ["press", "repeat"], do: :delete_forward

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "c", kind: kind, modifiers: mods})
       when kind in ["press", "repeat"] do
    if "ctrl" in (mods || []), do: :quit, else: {:text, "c"}
  end

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: "u", kind: kind, modifiers: mods})
       when kind in ["press", "repeat"] do
    if "ctrl" in (mods || []), do: :clear_line, else: {:text, "u"}
  end

  defp normalize_prompt_event(%ExRatatui.Event.Key{code: code, kind: kind})
       when kind in ["press", "repeat"] and is_binary(code) do
    cond do
      code == "space" -> {:text, " "}
      String.length(code) == 1 -> {:text, code}
      true -> :ignore
    end
  end

  defp normalize_prompt_event(_), do: :ignore

  defp normalize_confirm_event(%ExRatatui.Event.Key{code: "esc", kind: kind})
       when kind in ["press", "repeat"], do: :back

  defp normalize_confirm_event(%ExRatatui.Event.Key{code: "enter", kind: kind})
       when kind in ["press", "repeat"], do: :enter

  defp normalize_confirm_event(%ExRatatui.Event.Key{code: "c", kind: kind, modifiers: mods})
       when kind in ["press", "repeat"] do
    if "ctrl" in (mods || []), do: :quit, else: {:text, "c"}
  end

  defp normalize_confirm_event(%ExRatatui.Event.Key{code: code, kind: kind})
       when kind in ["press", "repeat"] and is_binary(code) do
    if String.length(code) == 1, do: {:text, code}, else: :ignore
  end

  defp normalize_confirm_event(_), do: :ignore

  defp normalize_help_event(%ExRatatui.Event.Key{code: "c", kind: kind, modifiers: mods})
       when kind in ["press", "repeat"] do
    if "ctrl" in (mods || []), do: :quit, else: :back
  end

  defp normalize_help_event(%ExRatatui.Event.Key{kind: kind}) when kind in ["press", "repeat"],
    do: :back

  defp normalize_help_event(_), do: :ignore

  @impl true
  def handle_info({:tui_job, ref, phase, payload}, %{state: state, jobs: jobs} = state_data) do
    job = Map.get(jobs, ref, %{})
    state = State.apply_job_message(state, ref, phase, payload)
    jobs = if phase in [:finished, :failed], do: Map.delete(jobs, ref), else: jobs
    # if job finished, clear active refs
    state =
      cond do
        phase in [:finished, :failed] and state.active_job == ref ->
          %{state | active_job: nil}

        phase in [:finished, :failed] and state.active_stream == ref ->
          %{state | active_stream: nil}

        true ->
          state
      end
      |> maybe_mark_job_started(ref, phase, job)

    {:noreply, %{state_data | state: state, jobs: jobs}}
  end

  def handle_info(_msg, state_data), do: {:noreply, state_data}

  @impl true
  def terminate(_reason, state_data) do
    _ = shutdown_jobs(state_data)
    :ok
  end

  defp maybe_mark_job_started(state, ref, :started, job) do
    case job[:kind] || state.output.meta[:kind] do
      :log_stream ->
        %{state | active_stream: ref}

      :task_exec ->
        %{state | active_job: ref}

      :refresh ->
        %{state | refreshing: true, refresh_seq: job[:request_seq] || state.refresh_seq}

      :inspect_remote ->
        %{state | loading: true, inspect_seq: job[:request_seq] || state.inspect_seq}

      _ ->
        state
    end
  end

  defp maybe_mark_job_started(state, _ref, _phase, _job), do: state

  defp dispatch_effects(state_data, effects) do
    Enum.reduce(effects, state_data, fn
      {:start_job, spec}, sd -> start_job(sd, spec)
      {:cancel_job, ref}, sd -> cancel_job(sd, ref)
      :quit, sd -> sd
      _, sd -> sd
    end)
  end

  defp start_job(%{state: state, runner: runner} = state_data, spec) do
    spec = Map.put_new(spec, :cwd, File.cwd!())

    case runner.start(spec, self()) do
      {:ok, ref, pid} ->
        jobs = Map.put(state_data.jobs, ref, Map.put(spec, :pid, pid))

        state =
          case spec[:kind] do
            :refresh -> %{state | refreshing: true}
            :inspect_remote -> %{state | loading: true}
            :task_exec -> %{state | active_job: ref}
            :log_stream -> %{state | active_stream: ref}
            _ -> state
          end

        %{state_data | jobs: jobs, state: state}

      {:error, reason} ->
        msg = "Failed to start #{spec[:kind]}: #{inspect(reason)}"

        %{
          state_data
          | state: %{
              state
              | status_message: msg,
                output: OutputBuffer.append(state.output, msg <> "\n")
            }
        }
    end
  end

  defp cancel_job(%{state: state, jobs: jobs, runner: runner} = state_data, ref) do
    case Map.get(jobs, ref) do
      %{pid: pid} when is_pid(pid) -> runner.cancel(ref, pid)
      _ -> :ok
    end

    state =
      case ref do
        r when r == state.active_stream ->
          %{
            state
            | active_stream: nil,
              status_message: "Log stream stopped",
              output: OutputBuffer.append(state.output, "\n[log stream stopped]\n")
          }

        r when r == state.active_job ->
          %{
            state
            | active_job: nil,
              status_message: "Cancelled",
              output: OutputBuffer.append(state.output, "\n[cancelled]\n")
          }

        _ ->
          state
      end

    %{state_data | state: state, jobs: Map.delete(jobs, ref)}
  end

  defp shutdown_jobs(%{jobs: jobs, runner: runner} = state_data) do
    Enum.each(jobs, fn {ref, job} ->
      pid = Map.get(job, :pid)
      if is_pid(pid), do: runner.cancel(ref, pid)
    end)

    %{state_data | jobs: %{}}
  rescue
    _ -> state_data
  end

  defp shutdown_jobs(%{jobs: jobs} = state_data) do
    Enum.each(jobs, fn {ref, job} ->
      pid = Map.get(job, :pid)
      if is_pid(pid), do: Runner.cancel(ref, pid)
    end)

    %{state_data | jobs: %{}}
  rescue
    _ -> state_data
  end

  defp shutdown_jobs(state_data), do: state_data

  # ── Layout ─────────────────────────────────────────────────

  defp render_dashboard(state, area) do
    [header_area, body_area, status_area, footer_area] =
      Layout.split(area, :vertical, [
        {:length, 3},
        {:min, 0},
        {:length, 1},
        {:length, 3}
      ])

    [nav_area, detail_area] =
      Layout.split(body_area, :horizontal, [
        {:percentage, 30},
        {:percentage, 70}
      ])

    header_widgets = render_header(state, header_area)
    nav_widgets = NavPanel.render(state, nav_area)
    detail_widgets = DetailPanel.render(state, detail_area)
    status_widgets = StatusBar.render(state, status_area)
    footer_widgets = render_footer(state, footer_area)

    header_widgets ++ nav_widgets ++ detail_widgets ++ status_widgets ++ footer_widgets
  end

  defp render_header(state, rect) do
    [
      {%Paragraph{
         text: Theme.brand_title(State.breadcrumb(state)),
         block: %Block{
           borders: [:all],
           border_type: :rounded,
           border_style: Theme.focused_border_style()
         }
       }, rect}
    ]
  end

  defp render_footer(state, rect) do
    [
      {%Paragraph{
         text: footer_line(state),
         block: %Block{
           borders: [:all],
           border_type: :rounded,
           border_style: Theme.unfocused_border_style()
         }
       }, rect}
    ]
  end

  defp footer_line(%State{show_help: true}),
    do: Theme.footer_line([{"any", "close help"}, {"q", "quit"}])

  defp footer_line(%State{modal: %{kind: :prompt}}),
    do:
      Theme.footer_line([
        {"type", "edit"},
        {"Enter", "submit"},
        {"Esc", "cancel"},
        {"Ctrl+C", "quit"}
      ])

  defp footer_line(%State{modal: %{kind: :confirm}}),
    do: Theme.footer_line([{"Enter/y", "confirm"}, {"Esc", "cancel"}])

  defp footer_line(%State{current_tab: :devices}),
    do:
      Theme.footer_line([
        {"j/k", "navigate"},
        {"Enter", "select"},
        {"r", "refresh"},
        {"d", "deploy"},
        {"s", "logs"},
        {"Tab", "tabs"},
        {"?", "help"},
        {"q", "quit"}
      ])

  defp footer_line(%State{current_tab: :tasks}),
    do:
      Theme.footer_line([
        {"j/k", "navigate"},
        {"Enter", "run"},
        {"Tab", "tabs"},
        {"?", "help"},
        {"q", "quit"}
      ])

  defp footer_line(%State{current_tab: :debug}),
    do:
      Theme.footer_line([
        {"j/k", "navigate"},
        {"Enter", "select"},
        {"i", "inspect"},
        {"Tab", "tabs"},
        {"?", "help"},
        {"q", "quit"}
      ])

  defp footer_line(%State{current_tab: :output}),
    do:
      Theme.footer_line([
        {"j/k", "scroll"},
        {"PgUp/PgDn", "page"},
        {"x", "clear"},
        {"Tab", "tabs"},
        {"?", "help"},
        {"q", "quit"}
      ])

  defp footer_line(_state), do: Theme.footer_line([{"Tab", "tabs"}, {"?", "help"}, {"q", "quit"}])

  defp render_modal(%State{modal: %{kind: :confirm, text: text}}, area) do
    render_centered(area, "Confirm", text)
  end

  defp render_modal(%State{modal: %{kind: :prompt, prompt: prompt, value: value}}, area) do
    render_centered(area, "Input", prompt <> "\n\n> " <> (value || "") <> "▌")
  end

  defp render_modal(_state, _area), do: []

  defp render_centered(area, title, text) do
    width = min(max(String.length(title) + 10, 50), max(area.width - 4, 20))
    height = min(8, max(area.height - 4, 5))
    x = area.x + max(div(area.width - width, 2), 0)
    y = area.y + max(div(area.height - height, 2), 0)
    rect = %Rect{x: x, y: y, width: width, height: height}

    [
      {%Clear{}, rect},
      {%Paragraph{
         text: text,
         block: %Block{
           title: title,
           borders: [:all],
           border_type: :rounded,
           border_style: Theme.focused_border_style()
         }
       }, rect}
    ]
  end
end
