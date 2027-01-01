defmodule Mix.Tasks.Dala.Debug do
  use Mix.Task

  @shortdoc "Interactive debugging for dala nodes"

  @moduledoc """
  Interactive debugging tools for remote Elixir nodes.

  ## Examples

      # Start interactive debug shell
      mix dala.debug

      # Inspect a process
      mix dala.debug --inspect MyApp.Worker

      # Evaluate code on remote node
      mix dala.debug --eval "MyApp.Config.get(:api_key)" --node dala_qa@192.168.1.5

      # Get memory report
      mix dala.debug --memory --node dala_qa@192.168.1.5

      # Get supervision tree
      mix dala.debug --tree --node dala_qa@192.168.1.5

  ## Options

    * `--inspect` - Process to inspect (module name or PID)
    * `--eval` - Code to evaluate on remote node
    * `--memory` - Show memory report
    * `--tree` - Show supervision tree
    * `--node` - Target node (default: local node)
    * `--trace` - Trace messages to/from a process
    * `--duration` - Trace duration in ms (default: 5000)
  """

  alias DalaDev.Debugger

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      DalaDev.CLI.configure_output([])

      {opts, _} =
        DalaDev.CLI.parse!(args,
          strict: [
            inspect: :string,
            eval: :string,
            memory: :boolean,
            tree: :boolean,
            node: :string,
            trace: :string,
            duration: :integer
          ],
          aliases: [
            i: :inspect,
            e: :eval,
            m: :memory,
            t: :tree,
            n: :node,
            d: :duration
          ]
        )

      hooks = Application.get_env(:dala_dev, :debug_task_hooks, %{})
      node = resolve_node(Keyword.get(opts, :node), hooks)

      cond do
        Keyword.get(opts, :inspect) ->
          inspect_process(node, Keyword.get(opts, :inspect), hooks)

        Keyword.get(opts, :eval) ->
          eval_remote(node, Keyword.get(opts, :eval), hooks)

        Keyword.get(opts, :memory) ->
          show_memory_report(node, hooks)

        Keyword.get(opts, :tree) ->
          show_supervision_tree(node, hooks)

        Keyword.get(opts, :trace) ->
          trace_messages(node, Keyword.get(opts, :trace), opts, hooks)

        true ->
          start_interactive_shell(node, hooks)
      end
    end
  end

  defp inspect_process(node, target_str), do: inspect_process(node, target_str, %{})

  defp inspect_process(node, target_str, hooks) do
    target = parse_process_ref(target_str)

    DalaDev.Output.step("Inspecting #{target_str} on #{node}")

    case Map.get(hooks, :inspect_process, &Debugger.inspect_process/2).(node, target) do
      {:ok, info} ->
        print_process_info(info)

      {:error, reason} ->
        DalaDev.Output.error("Failed to inspect process: #{inspect(reason)}")
    end
  end

  defp eval_remote(node, code), do: eval_remote(node, code, %{})

  defp eval_remote(node, code, hooks) do
    DalaDev.Output.step("Evaluating on #{node}")

    case Map.get(hooks, :eval_remote, &Debugger.eval_remote/2).(node, code) do
      {:ok, result} ->
        DalaDev.Output.info("Result:")
        IO.inspect(result)

      {:error, reason} ->
        DalaDev.Output.error("Failed to evaluate: #{inspect(reason)}")
    end
  end

  defp show_memory_report(node), do: show_memory_report(node, %{})

  defp show_memory_report(node, hooks) do
    DalaDev.Output.step("Getting memory report for #{node}")

    case Map.get(hooks, :memory_report, &Debugger.memory_report/1).(node) do
      {:ok, report} ->
        print_memory_report(report)

      {:error, reason} ->
        DalaDev.Output.error("Failed to get memory report: #{inspect(reason)}")
    end
  end

  defp show_supervision_tree(node), do: show_supervision_tree(node, %{})

  defp show_supervision_tree(node, hooks) do
    DalaDev.Output.step("Getting supervision tree for #{node}")

    case Map.get(hooks, :supervision_tree, fn n ->
           DalaDev.Debugger.get_supervision_tree(n, [])
         end).(node) do
      {:ok, tree} ->
        print_supervision_tree(tree)

      {:error, reason} ->
        DalaDev.Output.error("Failed to get supervision tree: #{inspect(reason)}")
    end
  end

  defp trace_messages(node, target_str, opts, hooks) do
    target = parse_process_ref(target_str)
    duration = Keyword.get(opts, :duration, 5000)

    DalaDev.Output.step("Tracing messages to/from #{target_str} for #{duration}ms")

    case Map.get(hooks, :trace_messages, &Debugger.trace_messages/3).(node, target,
           duration: duration
         ) do
      {:ok, messages} ->
        DalaDev.Output.info("Captured #{length(messages)} messages:")

        Enum.each(messages, fn msg ->
          print_trace_message(msg)
        end)

      {:error, reason} ->
        DalaDev.Output.error("Failed to trace messages: #{inspect(reason)}")
    end
  end

  defp start_interactive_shell(node, _hooks) do
    DalaDev.Output.step("Starting interactive debug shell on #{node}")
    DalaDev.Output.info("Type 'help' for commands, 'exit' to quit.")

    shell_loop(node)
  end

  defp shell_loop(node) do
    input = IO.gets("debug(#{node})> ") |> String.trim()

    case input do
      "help" ->
        print_help()
        shell_loop(node)

      "exit" ->
        :ok

      "node" ->
        DalaDev.Output.info("Current node: #{node}")
        shell_loop(node)

      "nodes" ->
        DalaDev.Output.info("Connected nodes: #{inspect(Node.list())}")
        shell_loop(node)

      "memory" ->
        show_memory_report(node)
        shell_loop(node)

      "tree" ->
        show_supervision_tree(node)
        shell_loop(node)

      "inspect " <> target ->
        inspect_process(node, target)
        shell_loop(node)

      "eval " <> code ->
        eval_remote(node, code)
        shell_loop(node)

      "" ->
        shell_loop(node)

      other ->
        DalaDev.Output.error("Unknown command: #{other}")
        DalaDev.Output.info("Type 'help' for available commands.")
        shell_loop(node)
    end
  end

  defp print_help do
    DalaDev.Output.info("""
    Available commands:
      help          - Show this help
      exit          - Exit debug shell
      node          - Show current node
      nodes         - List connected nodes
      memory        - Show memory report
      tree          - Show supervision tree
      inspect <target> - Inspect a process (module or PID)
      eval <code>  - Evaluate code on remote node
    """)
  end

  defp parse_process_ref(str) do
    case str do
      "self()" ->
        self()

      "self" ->
        self()

      str ->
        if String.starts_with?(str, ":") do
          String.to_atom(str)
        else
          String.to_existing_atom(str)
        end
    end
  rescue
    _ -> str
  end

  defp resolve_node(nil, _hooks), do: Node.self()

  defp resolve_node(node_name, _hooks) when is_binary(node_name) do
    String.to_atom(node_name)
  end

  defp print_process_info(info) do
    DalaDev.Output.info("Process: #{info.pid}")
    DalaDev.Output.info("Status: #{info.status}")
    DalaDev.Output.info("Memory: #{info.memory} bytes")
    DalaDev.Output.info("Reductions: #{info.reductions}")
    DalaDev.Output.info("Message queue length: #{info.message_queue_len}")
    DalaDev.Output.info("Current function: #{info.current_function}")

    if info.dictionary != [] do
      DalaDev.Output.info("\nProcess dictionary:")

      Enum.each(info.dictionary, fn {k, v} ->
        DalaDev.Output.info("  #{k}: #{inspect(v)}")
      end)
    end

    if info.state do
      DalaDev.Output.info("\nState:")
      IO.inspect(info.state, pretty: true)
    end
  end

  defp print_memory_report(report) do
    DalaDev.Output.info("""
    Memory Report for #{report.node || "local"}:
      Total: #{report.total}
      Processes: #{report.processes}
      System: #{report.system}
      Atom: #{report.atom}
      Binary: #{report.binary}
      Code: #{report.code}
      ETS: #{report.ets}
    """)
  end

  defp print_supervision_tree(tree) do
    DalaDev.Output.info("Supervision Tree:")
    DalaDev.Output.info(Jason.encode!(tree, pretty: true))
  end

  defp print_trace_message(msg) do
    type_str =
      case msg.type do
        :send -> "SEND"
        :receive -> "RECV"
        _ -> "UNKNOWN"
      end

    DalaDev.Output.info("[#{type_str}] #{msg.message}")
  end
end
