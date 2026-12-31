defmodule DalaDev.Evidence do
  @moduledoc """
  Shared external-command evidence runner.

  Runs a command (or an injected fake executor), captures its complete output,
  writes a full log artifact under `.dala/logs/`, and keeps a bounded trailing
  excerpt suitable for diagnostics and terminal output. Missing executables
  become structured results instead of raised exceptions.

  Options:
    * `:exec` — test seam `(cmd, args, opts) -> {output, exit_code}`
    * `:log_dir` — directory for log artifacts (default: `.dala/logs`)
    * `:retention` — number of newest log files to keep (default: 20)
    * `:max_lines` / `:max_bytes` — excerpt bounds (defaults: 40 / 8000)
    * `:stage` / `:label` — used in the artifact filename and diagnostic data
    * `:timeout`, `:cd`, `:env`, `:stderr_to_stdout` — forwarded to `System.cmd`
  """

  alias DalaDev.{Cmd, Diagnostic}

  @default_retention 20
  @default_max_lines 40
  @default_max_bytes 8_000

  defmodule Result do
    @moduledoc "Structured outcome of an external command invocation."
    @enforce_keys [:command, :args, :display, :ok, :output, :excerpt]
    defstruct [
      :command,
      :args,
      :display,
      :exit_code,
      :ok,
      :output,
      :excerpt,
      :log_path,
      :error,
      :duration_ms,
      :stage
    ]

    @type t :: %__MODULE__{}
  end

  @doc "Runs a command and returns an evidence result (never raises for tool failures)."
  @spec run(String.t(), [String.t()], keyword()) :: Result.t()
  def run(cmd, args, opts \\ []) when is_binary(cmd) and is_list(args) do
    log_dir = Keyword.get(opts, :log_dir) || default_log_dir()
    retention = Keyword.get(opts, :retention, @default_retention)
    max_lines = Keyword.get(opts, :max_lines, @default_max_lines)
    max_bytes = Keyword.get(opts, :max_bytes, @default_max_bytes)
    stage = Keyword.get(opts, :stage)
    start = System.monotonic_time(:millisecond)
    display = display_command(cmd, args)

    result =
      with :ok <- ensure_executable(cmd, opts),
           {:ok, {output, exit_code}} <- invoke(cmd, args, opts) do
        output = to_string(output || "")
        elapsed = System.monotonic_time(:millisecond) - start
        log_path = write_log(log_dir, cmd, args, output, exit_code, stage, opts)
        prune_logs(log_dir, retention)

        %Result{
          command: cmd,
          args: args,
          display: display,
          exit_code: exit_code,
          ok: exit_code == 0,
          output: output,
          excerpt: bounded_tail(output, max_lines, max_bytes),
          log_path: log_path,
          error: if(exit_code == 0, do: nil, else: :exit_status),
          duration_ms: elapsed,
          stage: stage
        }
      else
        {:error, {:missing_executable, name}} ->
          elapsed = System.monotonic_time(:millisecond) - start

          %Result{
            command: cmd,
            args: args,
            display: display,
            exit_code: nil,
            ok: false,
            output: "",
            excerpt: "executable not found: #{name}",
            log_path: nil,
            error: :missing_executable,
            duration_ms: elapsed,
            stage: stage
          }

        {:error, reason} ->
          elapsed = System.monotonic_time(:millisecond) - start
          output = "command failed: #{format_reason(reason)}"
          log_path = write_log(log_dir, cmd, args, output, nil, stage, opts)
          prune_logs(log_dir, retention)

          %Result{
            command: cmd,
            args: args,
            display: display,
            exit_code: nil,
            ok: false,
            output: output,
            excerpt: bounded_tail(output, max_lines, max_bytes),
            log_path: log_path,
            error: reason,
            duration_ms: elapsed,
            stage: stage
          }
      end

    result
  end

  @doc """
  Builds a diagnostic from an evidence result.
  """
  @spec diagnostic(Result.t(), String.t(), String.t(), keyword()) :: Diagnostic.t()
  def diagnostic(%Result{} = result, id, summary, opts \\ []) do
    severity = Keyword.get(opts, :severity, if(result.ok, do: :ok, else: :error))
    remediation = Keyword.get(opts, :remediation)

    data =
      %{
        command: result.display,
        exit_code: result.exit_code
      }
      |> maybe_put(:stage, result.stage)
      |> maybe_put(:error, result.error)
      |> Map.merge(Map.new(Keyword.get(opts, :data, %{})))

    Diagnostic.new(id, severity, summary, %{
      detail: detail_for(result, opts),
      remediation: remediation,
      log_path: result.log_path,
      data: data
    })
  end

  @doc "Returns the bounded trailing excerpt of command output."
  @spec bounded_tail(String.t(), non_neg_integer(), non_neg_integer()) :: String.t()
  def bounded_tail(output, max_lines \\ @default_max_lines, max_bytes \\ @default_max_bytes)
      when is_binary(output) do
    lines = String.split(output, "\n", trim: false)

    line_limited =
      if length(lines) > max_lines do
        Enum.take(lines, -max_lines)
      else
        lines
      end

    text = Enum.join(line_limited, "\n")
    truncate_bytes(text, max_bytes)
  end

  @doc "Returns the default log directory for the current project."
  @spec default_log_dir() :: String.t()
  def default_log_dir, do: Path.join(File.cwd!(), ".dala/logs")

  @doc "Prunes old `.log` artifacts in `log_dir`, keeping the newest `retention`."
  @spec prune_logs(term(), non_neg_integer()) :: :ok
  def prune_logs(log_dir, retention \\ @default_retention)

  def prune_logs(log_dir, _retention) when not is_binary(log_dir), do: :ok

  def prune_logs(log_dir, retention) do
    files =
      log_dir
      |> Path.join("*.log")
      |> Path.wildcard()
      |> Enum.map(fn path ->
        mtime =
          case File.stat(path, time: :posix) do
            {:ok, %{mtime: mtime}} -> mtime
            _ -> 0
          end

        {mtime, path}
      end)
      |> Enum.sort_by(fn {mtime, path} -> {mtime, path} end, :desc)
      |> Enum.map(fn {_mtime, path} -> path end)

    files
    |> Enum.drop(retention)
    |> Enum.each(&File.rm/1)

    :ok
  end

  # ── Internals ────────────────────────────────────────────────────────────────

  defp ensure_executable(cmd, opts) do
    cond do
      Keyword.has_key?(opts, :exec) ->
        :ok

      true ->
        if executable_exists?(cmd) do
          :ok
        else
          {:error, {:missing_executable, cmd}}
        end
    end
  end

  defp executable_exists?(cmd) do
    cond do
      String.contains?(cmd, "/") ->
        path = Path.expand(cmd)
        File.regular?(path) and executable_file?(path)

      true ->
        System.find_executable(cmd) != nil
    end
  end

  defp executable_file?(path) do
    case File.stat(path) do
      {:ok, %File.Stat{mode: mode}} -> Bitwise.band(mode, 0o111) != 0
      _ -> false
    end
  end

  defp invoke(cmd, args, opts) do
    reserved = [:exec, :log_dir, :retention, :max_lines, :max_bytes, :stage, :label, :timeout]
    sys_opts = opts |> Keyword.drop(reserved) |> Keyword.put_new(:stderr_to_stdout, true)

    cmd_opts =
      sys_opts
      |> Keyword.put(:timeout, Keyword.get(opts, :timeout, :infinity))
      |> Keyword.put(:exec, Keyword.get(opts, :exec))

    # Cmd.exec accepts :exec => nil poorly (calls nil); omit it when absent so
    # Cmd's default System.cmd-based executor is used.
    cmd_opts =
      case Keyword.get(cmd_opts, :exec) do
        nil -> Keyword.delete(cmd_opts, :exec)
        _ -> cmd_opts
      end

    case Cmd.exec(cmd, args, cmd_opts) do
      {:ok, {output, exit_code}} -> {:ok, {output, exit_code}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp write_log(log_dir, cmd, args, output, exit_code, stage, opts) do
    File.mkdir_p!(log_dir)

    sequence =
      System.unique_integer([:positive, :monotonic])
      |> Integer.to_string()
      |> String.pad_leading(12, "0")

    timestamp = Calendar.strftime(DateTime.utc_now(), "%Y%m%d-%H%M%S")
    label = sanitize(Keyword.get(opts, :label) || stage || Path.basename(cmd))
    path = Path.join(log_dir, "#{timestamp}-#{sequence}-#{label}.log")

    header = """
    command: #{display_command(cmd, args)}
    exit_code: #{inspect(exit_code)}
    stage: #{inspect(stage)}
    ---
    """

    File.write!(path, header <> output)
    path
  rescue
    _ -> nil
  end

  defp sanitize(value) do
    value
    |> to_string()
    |> String.replace(Regex.compile!("[^A-Za-z0-9_.-]+"), "_")
    |> String.trim("_")
    |> case do
      "" -> "command"
      text -> String.slice(text, 0, 40)
    end
  end

  defp display_command(cmd, args) do
    Enum.join([cmd | Enum.map(args, &to_string/1)], " ")
  end

  defp detail_for(%Result{} = result, opts) do
    case Keyword.get(opts, :detail) do
      fun when is_function(fun, 1) -> fun.(result)
      nil -> excerpt_detail(result)
      text -> text
    end
  end

  defp excerpt_detail(%Result{error: :missing_executable, command: cmd}) do
    "executable not found: #{cmd}"
  end

  defp excerpt_detail(%Result{exit_code: exit_code, excerpt: excerpt}) do
    base = if is_integer(exit_code), do: "exit #{exit_code}", else: "command failed"
    if excerpt == "", do: base, else: "#{base}\n#{excerpt}"
  end

  defp format_reason(:timeout), do: "timed out"
  defp format_reason({:crashed, reason}), do: "crashed: #{inspect(reason)}"
  defp format_reason(reason), do: inspect(reason)

  defp truncate_bytes(text, max_bytes) when byte_size(text) <= max_bytes, do: text

  defp truncate_bytes(text, max_bytes) when max_bytes <= 0 do
    binary_part(text, byte_size(text), 0)
  end

  defp truncate_bytes(text, max_bytes) do
    marker = "[...truncated...]\n"

    if max_bytes <= byte_size(marker) do
      tail_bytes(text, max_bytes)
    else
      tail = tail_bytes(text, max_bytes - byte_size(marker))
      marker <> tail
    end
  end

  defp tail_bytes(_text, count) when count <= 0, do: ""
  defp tail_bytes(text, count) when byte_size(text) <= count, do: text

  defp tail_bytes(text, count) do
    start = byte_size(text) - count
    binary_part(text, start, count) |> trim_leading_partial()
  end

  # If slicing happened in the middle of a UTF-8 grapheme, drop continuation
  # bytes at the start so the excerpt remains valid UTF-8.
  defp trim_leading_partial(<<byte, rest::binary>>) when Bitwise.band(byte, 0xC0) == 0x80 do
    trim_leading_partial(rest)
  end

  defp trim_leading_partial(text), do: text

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
