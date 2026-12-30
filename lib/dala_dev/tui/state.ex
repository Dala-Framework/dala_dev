defmodule DalaDev.Tui.State do
  @moduledoc """
  State struct and pure navigation/action logic for the dala_dev TUI.

  `handle_key/2` is a compatibility seam for simple key handling.
  `handle_action/2` is the canonical pure transition used by the app.
  """

  alias DalaDev.Tui.{Devices, OutputBuffer, Remote, Tasks}

  defstruct [
    :devices,
    :tasks,
    :remotes,
    :selected_device,
    :selected_task,
    :selected_remote,
    :current_tab,
    :nav_selected,
    :detail_selected,
    :focus,
    :show_help,
    :last_run_output,
    :refreshing,
    :loading,
    :status_message,
    :version_info,
    :modal,
    :output,
    :width,
    :height,
    :jobs,
    :active_job,
    :active_stream,
    :request_seq,
    :refresh_seq,
    :inspect_seq
  ]

  @type t :: %__MODULE__{}
  @tabs [:devices, :tasks, :output, :debug]

  @spec new([Devices.t()], [Tasks.t()], [Remote.t()]) :: t()
  def new(devices \\ [], tasks \\ [], remotes \\ []) do
    state = %__MODULE__{
      devices: devices,
      tasks: tasks,
      remotes: remotes,
      selected_device: List.first(devices),
      selected_task: default_task(tasks),
      selected_remote: List.first(remotes),
      current_tab: :devices,
      nav_selected: 0,
      detail_selected: 0,
      focus: :nav,
      show_help: false,
      last_run_output: nil,
      refreshing: false,
      loading: false,
      status_message: nil,
      version_info: nil,
      modal: nil,
      output: OutputBuffer.new(meta: %{kind: :output}),
      width: 120,
      height: 40,
      jobs: %{},
      active_job: nil,
      active_stream: nil,
      request_seq: 0,
      refresh_seq: 0,
      inspect_seq: 0
    }

    sync_selection(state)
  end

  defp default_task(tasks) do
    Enum.find(tasks, List.first(tasks), fn t -> is_map(t) end)
  end

  @spec nav_items(t()) :: [term()]
  def nav_items(%__MODULE__{current_tab: :devices, devices: devices}),
    do: Enum.map(devices, &{:device, &1})

  def nav_items(%__MODULE__{current_tab: :tasks, tasks: tasks}) do
    Enum.flat_map(Tasks.categories(), fn {cat, label} ->
      cat_tasks = Enum.filter(tasks, &(&1.category == cat))

      if cat_tasks != [],
        do: [{:category, label, cat_tasks} | Enum.map(cat_tasks, &{:task, &1})],
        else: []
    end)
  end

  def nav_items(%__MODULE__{current_tab: :output}), do: []

  def nav_items(%__MODULE__{current_tab: :debug, remotes: remotes}),
    do: Enum.map(remotes, &{:remote, &1})

  @spec detail_items(t()) :: [term()]
  def detail_items(%__MODULE__{current_tab: :devices, selected_device: nil}), do: []

  def detail_items(%__MODULE__{current_tab: :devices, selected_device: device}),
    do: device_detail(device)

  def detail_items(%__MODULE__{current_tab: :tasks, selected_task: nil}), do: []
  def detail_items(%__MODULE__{current_tab: :tasks, selected_task: task}), do: task_detail(task)

  def detail_items(%__MODULE__{
        current_tab: :output,
        output: output,
        last_run_output: last_run_output
      }) do
    cond do
      output.lines != [] -> output.lines
      is_binary(last_run_output) and last_run_output != "" -> [last_run_output]
      true -> ["No output yet. Run a task to see results here."]
    end
  end

  def detail_items(%__MODULE__{current_tab: :debug, selected_remote: nil}), do: []

  def detail_items(%__MODULE__{current_tab: :debug, selected_remote: remote}),
    do: remote_detail(remote)

  @spec breadcrumb(t()) :: String.t()
  def breadcrumb(%__MODULE__{current_tab: :devices, selected_device: device}),
    do: if(device, do: "Devices > #{device.name}", else: "Devices")

  def breadcrumb(%__MODULE__{current_tab: :tasks, selected_task: task}),
    do: if(task, do: "Tasks > #{task.name}", else: "Tasks")

  def breadcrumb(%__MODULE__{current_tab: :output}), do: "Output"

  def breadcrumb(%__MODULE__{current_tab: :debug, selected_remote: remote}),
    do: if(remote, do: "Debug > #{remote.node}", else: "Debug")

  @doc """
  Canonical action handler returning state and effects.
  """
  @spec handle_action(t(), term()) :: {t(), [term()]}
  def handle_action(%__MODULE__{modal: %{kind: :help}} = state, action) do
    case action do
      :help -> {%{state | modal: nil, show_help: false}, []}
      :back -> {%{state | modal: nil, show_help: false}, []}
      :enter -> {%{state | modal: nil, show_help: false}, []}
      :quit -> {state, [:quit]}
      _ -> {%{state | modal: nil, show_help: false}, []}
    end
  end

  def handle_action(%__MODULE__{modal: %{kind: :prompt} = prompt} = state, action) do
    case action do
      :back ->
        {%{state | modal: nil, status_message: "Cancelled"}, []}

      :enter ->
        submit_prompt(state, prompt)

      :delete_backward ->
        {%{state | modal: %{prompt | value: String.slice(prompt.value || "", 0..-2//1)}}, []}

      :clear_line ->
        {%{state | modal: %{prompt | value: ""}}, []}

      {:text, t} ->
        {%{state | modal: %{prompt | value: (prompt.value || "") <> t}}, []}

      :quit ->
        {state, [:quit]}

      _ ->
        {state, []}
    end
  end

  def handle_action(%__MODULE__{modal: %{kind: :confirm} = confirm} = state, action) do
    case action do
      :back -> {%{state | modal: nil, status_message: "Cancelled"}, []}
      :enter -> confirm_action(state, confirm)
      {:text, "y"} -> confirm_action(state, confirm)
      {:text, "Y"} -> confirm_action(state, confirm)
      {:text, _} -> {%{state | modal: nil, status_message: "Cancelled"}, []}
      :quit -> {state, [:quit]}
      _ -> {state, []}
    end
  end

  def handle_action(state, action) do
    case action do
      :quit -> {state, [:quit]}
      :help -> {%{state | modal: %{kind: :help}, show_help: true}, []}
      {:nav, dir} -> {move_selection(state, dir), []}
      {:tab, :next} -> {next_tab(state), []}
      {:tab, idx} when is_integer(idx) -> {jump_tab(state, idx), []}
      :enter -> handle_enter(state)
      :back -> handle_back(state)
      :refresh -> start_refresh(state)
      :inspect -> start_inspect(state)
      :deploy -> start_deploy(state)
      :stream_logs -> start_or_stop_log_stream(state)
      :clear_output -> {%{state | output: OutputBuffer.clear(state.output)}, []}
      {:scroll, delta} -> {scroll_output(state, delta), []}
      {:page, dir} -> {page_output(state, dir), []}
      {:resize, w, h} -> {%{state | width: w, height: h}, []}
      {:mouse, payload} -> handle_mouse(state, payload)
      _ -> {state, []}
    end
  end

  # Back-compat: plain "q" in old tests means "close help" state only, not quit app.
  # The App handles actual quit.
  def handle_key(%__MODULE__{show_help: true} = state, _key),
    do: %{state | show_help: false, modal: nil}

  def handle_key(state, "q"), do: %{state | show_help: false, modal: nil}
  def handle_key(state, "?"), do: %{state | show_help: true, modal: %{kind: :help}}

  def handle_key(state, key) when key in ["1", "2", "3", "4"] do
    idx = String.to_integer(key) - 1
    tab = Enum.at(@tabs, idx, :devices)

    state
    |> Map.merge(%{current_tab: tab, nav_selected: 0, detail_selected: 0})
    |> sync_selection()
  end

  def handle_key(state, key) when key in ["h", "left"], do: %{state | focus: :nav}
  def handle_key(state, key) when key in ["l", "right"], do: %{state | focus: :detail}
  def handle_key(state, "r"), do: %{state | refreshing: true}

  def handle_key(state, "d") do
    case state.selected_device do
      nil -> %{state | status_message: "No device selected"}
      device -> %{state | status_message: "Deploying to #{device.name}..."}
    end
  end

  def handle_key(state, "s") do
    case state.selected_device do
      nil -> %{state | status_message: "No device selected for log streaming"}
      device -> %{state | status_message: "Streaming logs from #{device.name}..."}
    end
  end

  def handle_key(state, "i") do
    case state.selected_remote do
      nil -> %{state | status_message: "No remote node selected"}
      remote -> %{state | status_message: "Inspecting #{remote.node}...", loading: true}
    end
  end

  def handle_key(state, key) when key in ["j", "down"], do: move_selection(state, :down)
  def handle_key(state, key) when key in ["k", "up"], do: move_selection(state, :up)
  def handle_key(state, "enter"), do: handle_enter_compat(state)
  def handle_key(state, "tab"), do: next_tab(state)
  def handle_key(state, _), do: state

  defp handle_back(state) do
    cond do
      state.active_stream ->
        {state, [{:cancel_job, state.active_stream}]}

      state.active_job ->
        {%{state | status_message: "Cancelling..."}, [{:cancel_job, state.active_job}]}

      state.focus == :detail ->
        {%{state | focus: :nav}, []}

      true ->
        {state, []}
    end
  end

  defp start_refresh(%{refreshing: true} = state), do: {state, []}

  defp start_refresh(state) do
    seq = state.request_seq + 1

    state = %{
      state
      | refreshing: true,
        request_seq: seq,
        refresh_seq: seq,
        status_message: "Refreshing devices..."
    }

    {state, [{:start_job, %{kind: :refresh, request_seq: seq}}]}
  end

  defp start_inspect(state) do
    case state.selected_remote do
      nil ->
        {%{state | status_message: "No remote node selected"}, []}

      remote ->
        if state.loading and state.inspect_seq != 0 and state.selected_remote != nil and
             state.selected_remote.node == remote.node do
          {state, []}
        else
          seq = state.request_seq + 1

          state = %{
            state
            | loading: true,
              request_seq: seq,
              inspect_seq: seq,
              status_message: "Inspecting #{remote.node}..."
          }

          {state,
           [
             {:start_job,
              %{kind: :inspect_remote, node: remote.node, request_seq: seq, target: remote.node}}
           ]}
        end
    end
  end

  defp start_deploy(state) do
    case state.selected_device do
      nil ->
        {%{state | status_message: "No device selected"}, []}

      device ->
        prompt = %{
          kind: :confirm,
          action: :deploy,
          device: device,
          text: "Deploy to #{device.name || device.id}? (Enter/y to confirm, Esc to cancel)"
        }

        {%{state | modal: prompt}, []}
    end
  end

  defp start_or_stop_log_stream(state) do
    cond do
      state.active_stream ->
        {state, [{:cancel_job, state.active_stream}]}

      is_nil(state.selected_device) ->
        {%{state | status_message: "No device selected for log streaming"}, []}

      true ->
        device = state.selected_device
        seq = state.request_seq + 1
        label = device.name || device.id || device.serial || "device"

        output =
          OutputBuffer.append(
            %{state.output | meta: %{kind: :logs, target: label}, follow: true},
            "[logs] streaming #{label}\n"
          )

        state = %{
          state
          | status_message: "Streaming logs from #{label}...",
            output: output,
            request_seq: seq,
            current_tab: :output
        }

        {state,
         [{:start_job, %{kind: :log_stream, device: device, target: label, request_seq: seq}}]}
    end
  end

  defp confirm_action(state, %{action: :deploy, device: device}) do
    if state.active_job do
      {%{state | modal: nil, status_message: "Another task is running. Cancel it first (Esc)."},
       []}
    else
      seq = state.request_seq + 1
      label = device.name || device.id || device.serial || "device"
      cmd = ["mix", "dala.deploy", "--device", device.id || device.serial]

      output =
        OutputBuffer.new(meta: %{kind: :deploy, target: label, command: Enum.join(cmd, " ")})

      output = OutputBuffer.append(output, "$ #{Enum.join(cmd, " ")}\n")

      state = %{
        state
        | modal: nil,
          active_job: {:pending, seq},
          request_seq: seq,
          current_tab: :output,
          output: output,
          status_message: "Deploying to #{label}..."
      }

      {state,
       [
         {:start_job,
          %{
            kind: :task_exec,
            request_seq: seq,
            target: label,
            command: cmd,
            label: "deploy #{label}"
          }}
       ]}
    end
  end

  defp confirm_action(state, %{action: :run_task, task: task, args: args}) do
    if state.active_job do
      {%{state | modal: nil, status_message: "Another task is running. Cancel it first (Esc)."},
       []}
    else
      seq = state.request_seq + 1
      cmd = ["mix", "dala.#{task.name}" | args]

      output =
        OutputBuffer.new(meta: %{kind: :task, task: task.name, command: Enum.join(cmd, " ")})

      output = OutputBuffer.append(output, "$ #{Enum.join(cmd, " ")}\n")

      state = %{
        state
        | modal: nil,
          active_job: {:pending, seq},
          request_seq: seq,
          current_tab: :output,
          output: output,
          status_message: "Running mix dala.#{task.name}..."
      }

      {state,
       [
         {:start_job,
          %{
            kind: :task_exec,
            request_seq: seq,
            target: task.name,
            command: cmd,
            label: "task #{task.name}"
          }}
       ]}
    end
  end

  defp submit_prompt(
         state,
         %{action: :task_args, task: task, args_acc: acc, remaining: [spec | rest]} = prompt
       ) do
    value = String.trim(prompt.value || "")
    value = if value == "", do: spec[:default] || "", else: value

    cond do
      spec[:required] and value == "" ->
        {%{state | status_message: "#{spec[:name]} is required"}, []}

      true ->
        acc = acc ++ if(value == "", do: [], else: [value])

        if rest == [] do
          maybe_confirm_task(%{state | modal: nil}, task, acc)
        else
          next = %{
            kind: :prompt,
            action: :task_args,
            task: task,
            args_acc: acc,
            remaining: rest,
            value: hd(rest)[:default] || "",
            prompt: hd(rest)[:prompt] || hd(rest)[:name]
          }

          {%{state | modal: next}, []}
        end
    end
  end

  defp handle_enter(%__MODULE__{current_tab: :tasks} = state) do
    items = nav_items(state)

    case Enum.at(items, state.nav_selected) do
      {:task, task} -> start_task(state, task)
      _ -> {state, []}
    end
  end

  defp handle_enter(%__MODULE__{current_tab: :devices} = state) do
    {handle_enter_compat(state), []}
  end

  defp handle_enter(%__MODULE__{current_tab: :debug} = state) do
    {handle_enter_compat(state), []}
  end

  defp handle_enter(state), do: {state, []}

  defp handle_enter_compat(%{focus: :nav, current_tab: :devices} = state) do
    case Enum.at(nav_items(state), state.nav_selected) do
      {:device, device} -> %{state | selected_device: device, detail_selected: 0}
      _ -> state
    end
  end

  defp handle_enter_compat(%{focus: :nav, current_tab: :tasks} = state) do
    case Enum.at(nav_items(state), state.nav_selected) do
      {:task, task} ->
        # compatibility path: old tests expect switching to output
        %{state | selected_task: task, detail_selected: 0, current_tab: :output}

      _ ->
        state
    end
  end

  defp handle_enter_compat(%{focus: :nav, current_tab: :debug} = state) do
    case Enum.at(nav_items(state), state.nav_selected) do
      {:remote, remote} -> %{state | selected_remote: remote, detail_selected: 0}
      _ -> state
    end
  end

  defp handle_enter_compat(state), do: state

  defp start_task(state, task) do
    cond do
      Map.get(task, :mode, :inline) == :shell_hint ->
        hint = Map.get(task, :shell_hint) || "Run in shell: mix dala.#{task.name}"

        output =
          OutputBuffer.append(
            OutputBuffer.new(meta: %{kind: :hint, task: task.name}),
            hint <> "\n"
          )

        {%{
           state
           | selected_task: task,
             current_tab: :output,
             output: output,
             status_message: "Task must run in a normal shell"
         }, []}

      (task.args_spec || []) != [] ->
        [spec | rest] = task.args_spec

        prompt = %{
          kind: :prompt,
          action: :task_args,
          task: task,
          args_acc: [],
          remaining: [spec | rest],
          value: spec[:default] || "",
          prompt: spec[:prompt] || spec[:name]
        }

        {%{state | selected_task: task, modal: prompt, status_message: "Enter task arguments"},
         []}

      Map.get(task, :confirm, false) ->
        {%{
           state
           | selected_task: task,
             modal: %{
               kind: :confirm,
               action: :run_task,
               task: task,
               args: [],
               text: "Run #{Tasks.command_preview(task, [])}? (Enter/y to confirm, Esc to cancel)"
             }
         }, []}

      true ->
        maybe_confirm_task(%{state | selected_task: task}, task, [])
    end
  end

  defp maybe_confirm_task(state, task, args) do
    if Map.get(task, :confirm, false) do
      {%{
         state
         | modal: %{
             kind: :confirm,
             action: :run_task,
             task: task,
             args: args,
             text: "Run #{Tasks.command_preview(task, args)}? (Enter/y to confirm, Esc to cancel)"
           }
       }, []}
    else
      confirm_action(state, %{action: :run_task, task: task, args: args})
    end
  end

  defp scroll_output(state, delta) do
    vh = max(state.height - 8, 5)
    %{state | output: OutputBuffer.scroll(state.output, delta, vh), current_tab: :output}
  end

  defp page_output(state, dir) do
    vh = max(state.height - 8, 5)
    %{state | output: OutputBuffer.page(state.output, dir, vh), current_tab: :output}
  end

  defp handle_mouse(state, %{kind: :scroll, delta: delta}), do: {scroll_output(state, delta), []}

  defp handle_mouse(state, %{kind: :click, x: _x, y: _y}) do
    # Minimal: clicks are accepted but not fully mapped (keyboard is canonical).
    {state, []}
  end

  defp handle_mouse(state, _), do: {state, []}

  defp jump_tab(state, idx) do
    tab = Enum.at(@tabs, idx, :devices)
    %{state | current_tab: tab, nav_selected: 0, detail_selected: 0} |> sync_selection()
  end

  defp next_tab(state) do
    current_idx = Enum.find_index(@tabs, &(&1 == state.current_tab)) || 0
    next_idx = rem(current_idx + 1, length(@tabs))
    tab = Enum.at(@tabs, next_idx)
    %{state | current_tab: tab, nav_selected: 0, detail_selected: 0} |> sync_selection()
  end

  defp sync_selection(state) do
    items = nav_items(state)

    idx = clamp_index(state.nav_selected, items)
    idx = ensure_selectable(items, idx, :down)

    idx =
      case Enum.at(items, idx) do
        {:category, _, _} -> ensure_selectable(items, max(idx - 1, 0), :up)
        _ -> idx
      end

    selected = Enum.at(items, idx)
    state = %{state | nav_selected: idx}

    case state.current_tab do
      :devices -> %{state | selected_device: selected_device(selected, state.selected_device)}
      :tasks -> %{state | selected_task: selected_task(selected, state.selected_task)}
      :debug -> %{state | selected_remote: selected_remote(selected, state.selected_remote)}
      _ -> state
    end
  end

  defp selected_device({:device, d}, _), do: d
  defp selected_device(_, existing), do: existing
  defp selected_task({:task, t}, _), do: t
  defp selected_task(_, existing), do: existing
  defp selected_remote({:remote, r}, _), do: r
  defp selected_remote(_, existing), do: existing

  defp clamp_index(_idx, []), do: 0
  defp clamp_index(idx, items), do: idx |> max(0) |> min(length(items) - 1)

  defp ensure_selectable(items, idx, dir) do
    cond do
      items == [] ->
        0

      match?({:category, _, _}, Enum.at(items, idx)) and dir == :down ->
        ensure_selectable(items, min(idx + 1, length(items) - 1), dir)

      match?({:category, _, _}, Enum.at(items, idx)) and dir == :up ->
        ensure_selectable(items, max(idx - 1, 0), dir)

      true ->
        idx
    end
  end

  defp move_selection(%{focus: :nav} = state, direction) do
    items = nav_items(state)
    max_idx = max(length(items) - 1, 0)

    delta =
      case direction do
        :down -> 1
        :up -> -1
        _ -> 0
      end

    new_selected = (state.nav_selected + delta) |> max(0) |> min(max_idx)
    new_selected = skip_category(items, new_selected, direction_atom(direction), max_idx)
    selected = Enum.at(items, new_selected)
    state = %{state | nav_selected: new_selected}

    case state.current_tab do
      :devices ->
        case selected do
          {:device, d} -> %{state | selected_device: d}
          _ -> state
        end

      :tasks ->
        case selected do
          {:task, t} -> %{state | selected_task: t}
          _ -> state
        end

      :debug ->
        case selected do
          {:remote, r} -> %{state | selected_remote: r}
          _ -> state
        end

      _ ->
        state
    end
  end

  defp move_selection(%{focus: :detail} = state, direction) do
    items = detail_items(state)
    max_idx = max(length(items) - 1, 0)

    delta =
      case direction do
        :down -> 1
        :up -> -1
        _ -> 0
      end

    %{state | detail_selected: min(max(state.detail_selected + delta, 0), max_idx)}
  end

  defp direction_atom(:down), do: :down
  defp direction_atom(:up), do: :up
  defp direction_atom(_), do: :down

  defp skip_category(items, idx, direction, max_idx) do
    cond do
      idx > max_idx ->
        idx

      match?({:category, _, _}, Enum.at(items, idx)) and direction == :down and idx < max_idx ->
        skip_category(items, idx + 1, direction, max_idx)

      match?({:category, _, _}, Enum.at(items, idx)) and direction == :up and idx > 0 ->
        skip_category(items, idx - 1, direction, max_idx)

      match?({:category, _, _}, Enum.at(items, idx)) and direction == :down ->
        idx

      true ->
        idx
    end
  end

  @spec device_detail(Devices.t()) :: [String.t()]
  def device_detail(%Devices{} = device) do
    node_info = if device.node, do: "Node: #{device.node}", else: "Node: not connected"
    dist_info = if device.dist_port, do: "Dist Port: #{device.dist_port}", else: "Dist Port: N/A"

    [
      Devices.platform_icon(device) <> " " <> device.name,
      "",
      "Platform:  #{device.platform}",
      "Type:      #{device.type}",
      "Status:    #{Devices.status_label(device)}",
      "Serial:    #{device.serial || "N/A"}",
      "Version:   #{device.version || "N/A"}",
      node_info,
      dist_info,
      "",
      "Press d to deploy",
      "Press s to stream logs"
    ]
  end

  @spec task_detail(Tasks.t()) :: [String.t()]
  def task_detail(%Tasks{} = task) do
    args =
      case task.args_spec || [] do
        [] ->
          "none"

        specs ->
          Enum.map_join(specs, ", ", fn s -> "#{s.name}#{if s.required, do: "*", else: ""}" end)
      end

    mode =
      case Map.get(task, :mode, :inline) do
        :shell_hint -> "shell only (cannot run inside TUI)"
        _ -> "runnable in TUI"
      end

    [
      "mix dala.#{task.name}",
      "",
      "Category: #{task.category}",
      "Mode: #{mode}",
      "Args: #{args}",
      "Confirm: #{if Map.get(task, :confirm, false), do: "yes", else: "no"}",
      "",
      task.description,
      "",
      Map.get(task, :shell_hint) || "Press Enter to run"
    ]
  end

  @spec remote_detail(Remote.t()) :: [String.t()]
  def remote_detail(%Remote{} = remote) do
    version_section = [
      "Node:    #{remote.node}",
      "Dala:    #{remote.version || "N/A"}",
      "OTP:     #{remote.otp_version || "N/A"}",
      "ERTS:    #{remote.erts_version || "N/A"}",
      "App:     #{remote.app_version || "N/A"}"
    ]

    connection_section =
      if remote.latency_ms,
        do: ["Latency: #{Float.round(remote.latency_ms, 1)}ms"],
        else: ["Latency: measuring..."]

    screen_section =
      if remote.current_screen, do: ["", "Screen: #{remote.current_screen}"], else: []

    assigns_section =
      if is_map(remote.assigns) and map_size(remote.assigns) > 0 do
        ["", "Assigns:"] ++ Enum.map(remote.assigns, fn {k, v} -> "  #{k}: #{inspect(v)}" end)
      else
        []
      end

    memory_section =
      if is_map(remote.memory) and map_size(remote.memory) > 0 do
        ["", "Memory:"] ++ Enum.map(remote.memory, fn {k, v} -> "  #{k}: #{format_bytes(v)}" end)
      else
        []
      end

    process_section =
      if remote.process_count, do: ["Processes: #{remote.process_count}"], else: []

    error_section = if remote.error, do: ["", "Error: #{remote.error}"], else: []

    version_section ++
      connection_section ++
      screen_section ++ assigns_section ++ memory_section ++ process_section ++ error_section
  end

  defp format_bytes(bytes) when is_integer(bytes) do
    cond do
      bytes >= 1_000_000_000 -> "#{Float.round(bytes / 1_000_000_000, 1)} GB"
      bytes >= 1_000_000 -> "#{Float.round(bytes / 1_000_000, 1)} MB"
      bytes >= 1_000 -> "#{Float.round(bytes / 1_000, 1)} KB"
      true -> "#{bytes} B"
    end
  end

  defp format_bytes(_), do: "N/A"

  @doc "Apply async job message to state. Returns updated state."
  @spec apply_job_message(t(), reference(), atom(), term()) :: t()
  def apply_job_message(state, ref, :started, meta) do
    case meta[:kind] do
      :log_stream ->
        %{
          state
          | active_stream: ref,
            status_message: state.status_message || "Log stream started"
        }

      :refresh ->
        %{state | refreshing: true}

      :inspect_remote ->
        %{state | loading: true}

      :task_exec ->
        %{state | active_job: ref}

      _ ->
        state
    end
  end

  def apply_job_message(state, ref, :output, chunk) do
    if ref == state.active_job or ref == state.active_stream or
         state.active_job == {:pending, state.request_seq} do
      %{state | output: OutputBuffer.append(state.output, chunk)}
    else
      # allow output for active refs only
      if ref == state.active_job or ref == state.active_stream do
        %{state | output: OutputBuffer.append(state.output, chunk)}
      else
        state
      end
    end
  end

  def apply_job_message(state, ref, :finished, result) do
    cond do
      match?(%{kind: :refresh}, result) ->
        if not state.refreshing or ref_stale_refresh?(state, ref, result) do
          state
        else
          devices = result[:devices] || state.devices
          remotes = normalize_remotes(result[:remotes] || state.remotes)

          state = %{
            state
            | devices: devices,
              remotes: remotes,
              refreshing: false,
              status_message: "Refreshed"
          }

          state |> sync_after_refresh() |> sync_nav_index()
        end

      match?(%{kind: :inspect_remote}, result) ->
        cond do
          not state.loading ->
            state

          true ->
            remote = result[:remote]

            if is_nil(remote) do
              %{state | loading: false, status_message: "Inspect failed"}
            else
              remotes = upsert_remote(state.remotes, remote)

              %{
                state
                | loading: false,
                  remotes: remotes,
                  selected_remote: remote,
                  status_message: "Inspected #{remote.node}"
              }
            end
        end

      ref == state.active_job or match?({:pending, _}, state.active_job) ->
        status = result[:exit_status]
        duration = result[:duration_ms]

        msg =
          case status do
            0 -> "Task completed#{if duration, do: " (#{duration}ms)", else: ""}"
            nil -> "Task completed"
            n -> "Task failed (exit #{n})"
          end

        output = OutputBuffer.append(state.output, "\n[#{msg}]\n")

        %{
          state
          | active_job: nil,
            output: output,
            status_message: msg,
            last_run_output: Enum.join(output.lines, "\n")
        }

      ref == state.active_stream ->
        output = OutputBuffer.append(state.output, "\n[log stream ended]\n")
        %{state | active_stream: nil, output: output, status_message: "Log stream ended"}

      true ->
        state
    end
  end

  def apply_job_message(state, ref, :failed, reason) do
    msg = "Action failed: #{format_reason(reason)}"
    output = OutputBuffer.append(state.output, "\n[#{msg}]\n")

    cond do
      ref == state.active_job or match?({:pending, _}, state.active_job) ->
        %{state | active_job: nil, output: output, status_message: msg}

      ref == state.active_stream ->
        %{state | active_stream: nil, output: output, status_message: msg}

      state.loading ->
        %{state | loading: false, output: output, status_message: msg}

      state.refreshing ->
        %{state | refreshing: false, output: output, status_message: msg}

      true ->
        %{state | output: output, status_message: msg}
    end
  end

  defp ref_stale_refresh?(_state, _ref, _result), do: false

  defp normalize_remotes(remotes) do
    Enum.map(remotes, fn
      %Remote{} = r -> r
      %{node: node} = m -> struct(Remote, Map.put(m, :node, node))
      node when is_atom(node) -> %Remote{node: node}
      other -> %Remote{node: :unknown, error: inspect(other)}
    end)
  end

  defp upsert_remote(remotes, %Remote{node: node} = remote) do
    found = Enum.any?(remotes, &(&1.node == node))
    list = if found, do: remotes, else: remotes ++ [remote]

    Enum.map(list, fn
      %{node: ^node} -> remote
      r -> r
    end)
  end

  defp sync_after_refresh(state) do
    selected_device = keep_selected(state.devices, state.selected_device, &(&1.id || &1.serial))
    selected_remote = keep_selected(state.remotes, state.selected_remote, & &1.node)
    %{state | selected_device: selected_device, selected_remote: selected_remote}
  end

  defp sync_nav_index(%__MODULE__{current_tab: :devices} = state) do
    idx = index_by(state.devices, state.selected_device, &(&1.id || &1.serial))
    %{state | nav_selected: idx}
  end

  defp sync_nav_index(%__MODULE__{current_tab: :debug} = state) do
    idx = index_by(state.remotes, state.selected_remote, & &1.node)
    %{state | nav_selected: idx}
  end

  defp sync_nav_index(state),
    do: %{state | nav_selected: clamp_index(state.nav_selected, nav_items(state))}

  defp index_by([], _selected, _keyfun), do: 0
  defp index_by(_list, nil, _keyfun), do: 0

  defp index_by(list, selected, keyfun) do
    key = keyfun.(selected)

    case Enum.find_index(list, fn item -> keyfun.(item) == key end) do
      nil -> 0
      i -> i
    end
  end

  defp keep_selected(list, nil, _key), do: List.first(list)

  defp keep_selected(list, selected, keyfun) do
    key = keyfun.(selected)
    Enum.find(list, List.first(list), fn item -> keyfun.(item) == key end)
  end

  defp format_reason(:cancelled), do: "cancelled"
  defp format_reason(:timeout), do: "timeout"
  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason), do: inspect(reason)
end
