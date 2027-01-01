defmodule DalaDev.MixTaskHelp do
  @moduledoc """
  Shared short-help support for Mix tasks in this repository.

  Detects `-h`/`--help` in raw argv and prints a short, task-specific guide
  (summary + example) without running the task.
  """

  alias DalaDev.Output
  alias DalaDev.Utils

  @max_examples 6

  @doc """
  Prints short help for `module` when `args` contain `-h` or `--help`.

  Returns `true` when help was printed, otherwise `false`.
  """
  @spec maybe_print_help(list(String.t()) | nil, module()) :: boolean()
  def maybe_print_help(args, module) when is_atom(module) do
    if help_requested?(args) do
      Output.configure(quiet: false, json: false)
      render(module) |> Enum.each(&Output.info/1)
      true
    else
      false
    end
  end

  @doc """
  Returns true when normalized argv requests help.
  """
  @spec help_requested?(list(String.t()) | nil) :: boolean()
  def help_requested?(args) do
    args
    |> normalize(args)
    |> Enum.any?(&(&1 in ["-h", "--help"]))
  end

  defp normalize(args, _original) when is_list(args), do: Utils.normalize_cli_args(args)
  defp normalize(_args, _original), do: []

  @doc """
  Builds the short help lines for a Mix task module.
  """
  @spec render(module()) :: [String.t()]
  def render(module) when is_atom(module) do
    task_name = safe_task_name(module)
    shortdoc = safe_shortdoc(module)
    examples = examples(module, task_name)

    summary =
      case shortdoc do
        nil -> "mix #{task_name}"
        "" -> "mix #{task_name}"
        text -> "mix #{task_name} — #{text}"
      end

    [summary, "", "Examples:" | Enum.map(examples, &("  " <> &1))]
  end

  @doc false
  @spec examples(module(), String.t()) :: [String.t()]
  def examples(module), do: examples(module, safe_task_name(module))

  def examples(module, task_name) when is_binary(task_name) do
    module
    |> safe_moduledoc()
    |> extract_examples(task_name)
    |> case do
      [] -> ["mix #{task_name}"]
      lines -> lines
    end
  end

  defp extract_examples(nil, _task_name), do: []

  defp extract_examples(moduledoc, task_name) when is_binary(moduledoc) do
    command_prefix = "mix #{task_name}"

    moduledoc
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing/1)
    |> Enum.filter(fn line ->
      trimmed = String.trim(line)
      String.starts_with?(trimmed, command_prefix)
    end)
    |> Enum.map(&String.trim/1)
    |> Enum.uniq()
    |> Enum.take(@max_examples)
  end

  defp extract_examples(_other, _task_name), do: []

  defp safe_task_name(module) do
    Mix.Task.task_name(module)
  rescue
    _ -> module |> Module.split() |> List.last() |> Macro.underscore() |> String.replace("_", ".")
  end

  defp safe_shortdoc(module) do
    case Mix.Task.shortdoc(module) do
      text when is_binary(text) and text != "" -> text
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp safe_moduledoc(module) do
    case Mix.Task.moduledoc(module) do
      text when is_binary(text) -> text
      {_, text} when is_binary(text) -> text
      _ -> fetch_moduledoc(module)
    end
  rescue
    _ -> fetch_moduledoc(module)
  end

  defp fetch_moduledoc(module) do
    case Code.fetch_docs(module) do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} when is_binary(doc) -> doc
      {:docs_v1, _, _, _, :none, _, _} -> nil
      _ -> nil
    end
  rescue
    _ -> nil
  end
end
