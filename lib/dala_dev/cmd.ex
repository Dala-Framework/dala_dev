defmodule DalaDev.Cmd do
  @moduledoc """
  Shared external-command runner for dala_dev.

  Wraps `System.cmd/3` with timeout handling, an injectable `:exec` test seam,
  and consistent `{:ok, _}` / `{:error, _}` return values so callers do not
  have to reimplement process handling.
  """

  @doc """
  Runs an external command and returns its raw output and exit code.

  Returns `{:ok, {output, exit_code}}` on completion (including non-zero exit
  codes) or `{:error, reason}` when the command times out (`:timeout`) or the
  executor crashes (`{:crashed, reason}`).

  ## Options

    * `:timeout` — milliseconds to wait, or `:infinity` (default `:infinity`)
    * `:stderr_to_stdout` — whether to merge stderr into output (default `true`
      for the real executor)
    * `:cd` — working directory for the command
    * `:env` — environment variables to set (`[{String.t(), String.t() | nil}]`)
    * `:exec` — test seam `(cmd, args, opts) -> {output, exit_code}`
  """
  @spec exec(String.t(), [String.t()], keyword()) ::
          {:ok, {String.t(), integer()}} | {:error, term()}
  def exec(cmd, args, opts \\ []) when is_binary(cmd) and is_list(args) do
    timeout = Keyword.get(opts, :timeout, :infinity)
    exec_fun = Keyword.get(opts, :exec, &system_exec/3)
    sys_opts = Keyword.take(opts, [:stderr_to_stdout, :cd, :env])

    case run_fun(fn -> exec_fun.(cmd, args, sys_opts) end, timeout) do
      {:ok, {output, exit_code}} when is_binary(output) and is_integer(exit_code) ->
        {:ok, {output, exit_code}}

      {:ok, other} ->
        {:error, {:invalid_result, other}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Runs an external command and trims its output.

  Returns `{:ok, trimmed_output}` on exit code 0 and `{:error, trimmed_output}`
  on non-zero exit. Timeout and crash errors from `exec/3` are passed through
  (`{:error, :timeout}`, `{:error, {:crashed, reason}}`).
  """
  @spec run(String.t(), [String.t()], keyword()) :: {:ok, String.t()} | {:error, term()}
  def run(cmd, args, opts \\ []) do
    case exec(cmd, args, opts) do
      {:ok, {output, 0}} -> {:ok, String.trim(output)}
      {:ok, {output, _exit_code}} -> {:error, String.trim(output)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp run_fun(fun, :infinity) do
    try do
      {:ok, fun.()}
    rescue
      e -> {:error, {:crashed, {e, __STACKTRACE__}}}
    catch
      kind, reason -> {:error, {:crashed, {kind, reason}}}
    end
  end

  defp run_fun(fun, timeout) when is_integer(timeout) and timeout >= 0 do
    task =
      Task.async(fn ->
        try do
          {:ok, fun.()}
        rescue
          e -> {:crashed, {e, __STACKTRACE__}}
        catch
          kind, reason -> {:crashed, {kind, reason}}
        end
      end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, {:ok, value}} -> {:ok, value}
      {:ok, {:crashed, reason}} -> {:error, {:crashed, reason}}
      {:exit, reason} -> {:error, {:crashed, reason}}
      nil -> {:error, :timeout}
    end
  end

  defp system_exec(cmd, args, opts) do
    System.cmd(cmd, args, Keyword.put_new(opts, :stderr_to_stdout, true))
  rescue
    e -> {Exception.message(e), 127}
  end
end
