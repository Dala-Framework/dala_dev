defmodule DalaDev.Tui.Runner do
  @moduledoc """
  Behaviour and default implementation for TUI side-effect jobs.

  Jobs run outside the App process and send normalized messages back to the owner.
  """

  @callback start(map()) :: {:ok, reference()} | {:error, term()}
  @callback cancel(reference()) :: :ok

  @type job_spec :: %{
          required(:kind) => atom(),
          optional(:target) => term(),
          optional(:command) => [String.t()],
          optional(:cwd) => String.t(),
          optional(:meta) => map(),
          optional(:fun) => (-> term())
        }

  @spec start(job_spec(), pid()) :: {:ok, reference(), pid()} | {:error, term()}
  def start(spec, owner \\ self()) do
    ref = make_ref()

    case Task.start(fn -> run_job(ref, spec, owner) end) do
      {:ok, pid} ->
        Process.monitor(pid)

        send(
          owner,
          {:tui_job, ref, :started,
           %{kind: spec[:kind], target: spec[:target], meta: spec[:meta] || %{}}}
        )

        {:ok, ref, pid}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec cancel(reference(), pid() | nil) :: :ok
  def cancel(ref, pid \\ nil) do
    if is_pid(pid) and Process.alive?(pid), do: send(pid, {:tui_job_cancel, ref})
    :ok
  end

  defp run_job(ref, %{kind: :task_exec} = spec, owner) do
    cmd = spec[:command] || []
    cwd = spec[:cwd] || File.cwd!()
    started = System.monotonic_time(:millisecond)

    {executable, args} =
      case cmd do
        [exe | rest] -> {System.find_executable(exe) || exe, rest}
        _ -> {System.find_executable("mix") || "mix", []}
      end

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :use_stdio,
        args: args,
        cd: String.to_charlist(cwd),
        env:
          Enum.map(System.get_env(), fn {k, v} ->
            {String.to_charlist(k), String.to_charlist(v)}
          end)
      ])

    stream_port(ref, owner, port, started)
  rescue
    e -> send(owner, {:tui_job, ref, :failed, Exception.message(e)})
  catch
    kind, reason -> send(owner, {:tui_job, ref, :failed, {kind, reason}})
  end

  defp run_job(ref, %{kind: :refresh} = spec, owner) do
    devices = safe(spec[:devices_fun] || fn -> DalaDev.Tui.Devices.list() end, [])
    remotes_nodes = safe(spec[:nodes_fun] || fn -> DalaDev.Tui.Remote.connected_nodes() end, [])
    query_fun = spec[:query_fun] || fn node -> DalaDev.Tui.Remote.query(node) end

    remotes =
      Enum.map(remotes_nodes, fn node ->
        safe(fn -> query_fun.(node) end, %{node: node, error: "query failed"})
      end)

    send(owner, {:tui_job, ref, :finished, %{kind: :refresh, devices: devices, remotes: remotes}})
  rescue
    e -> send(owner, {:tui_job, ref, :failed, Exception.message(e)})
  catch
    kind, reason -> send(owner, {:tui_job, ref, :failed, {kind, reason}})
  end

  defp run_job(ref, %{kind: :inspect_remote} = spec, owner) do
    node = spec[:node]
    query_fun = spec[:query_fun] || fn n -> DalaDev.Tui.Remote.query(n) end
    remote = safe(fn -> query_fun.(node) end, %{node: node, error: "inspect failed"})
    send(owner, {:tui_job, ref, :finished, %{kind: :inspect_remote, remote: remote}})
  rescue
    e -> send(owner, {:tui_job, ref, :failed, Exception.message(e)})
  catch
    kind, reason -> send(owner, {:tui_job, ref, :failed, {kind, reason}})
  end

  defp run_job(ref, %{kind: :log_stream} = spec, owner) do
    target = spec[:target]
    send(owner, {:tui_job, ref, :output, "Log streaming started for #{inspect(target)}\n"})
    # Minimal polling fallback for Android/logcat; best-effort.
    case spec[:device] do
      %{platform: :android, serial: serial} when is_binary(serial) ->
        cmd = ["adb", "-s", serial, "logcat", "-v", "time"]
        executable = System.find_executable("adb") || "adb"

        port =
          Port.open({:spawn_executable, executable}, [
            :binary,
            :exit_status,
            :stderr_to_stdout,
            :use_stdio,
            args: tl(cmd)
          ])

        stream_port(ref, owner, port, System.monotonic_time(:millisecond))

      %{platform: :ios, serial: serial} when is_binary(serial) ->
        stream_ios_poll(ref, owner, serial)

      _ ->
        send(owner, {:tui_job, ref, :failed, "No supported log stream target"})
    end
  rescue
    e -> send(owner, {:tui_job, ref, :failed, Exception.message(e)})
  end

  defp run_job(ref, %{kind: kind} = spec, owner) do
    fun = spec[:fun] || fn -> %{kind: kind} end
    result = fun.()
    send(owner, {:tui_job, ref, :finished, result})
  rescue
    e -> send(owner, {:tui_job, ref, :failed, Exception.message(e)})
  catch
    kind, reason -> send(owner, {:tui_job, ref, :failed, {kind, reason}})
  end

  defp stream_port(ref, owner, port, started) do
    receive do
      {^port, {:data, data}} ->
        send(owner, {:tui_job, ref, :output, data})
        stream_port(ref, owner, port, started)

      {^port, {:exit_status, status}} ->
        duration = System.monotonic_time(:millisecond) - started
        send(owner, {:tui_job, ref, :finished, %{exit_status: status, duration_ms: duration}})

      {:tui_job_cancel, ^ref} ->
        safe(fn -> Port.close(port) end, :ok)
        send(owner, {:tui_job, ref, :failed, :cancelled})
    after
      300_000 ->
        safe(fn -> Port.close(port) end, :ok)
        send(owner, {:tui_job, ref, :failed, :timeout})
    end
  end

  defp stream_ios_poll(ref, owner, udid) do
    seen = MapSet.new()
    do_ios_poll(ref, owner, udid, seen)
  end

  defp do_ios_poll(ref, owner, udid, seen) do
    receive do
      {:tui_job_cancel, ^ref} ->
        send(owner, {:tui_job, ref, :finished, %{kind: :log_stream_stopped}})
    after
      0 ->
        case DalaDev.LogCollector.collect_ios_sim_logs(udid, last: 50) do
          {:ok, output} ->
            lines = String.split(output, "\n", trim: true)

            {new_seen, new_lines} =
              Enum.reduce(lines, {seen, []}, fn line, {s, acc} ->
                if MapSet.member?(s, line),
                  do: {s, acc},
                  else: {MapSet.put(s, line), acc ++ [line]}
              end)

            if new_lines != [],
              do: send(owner, {:tui_job, ref, :output, Enum.join(new_lines, "\n") <> "\n"})

            Process.sleep(1000)
            do_ios_poll(ref, owner, udid, new_seen)

          {:error, reason} ->
            send(owner, {:tui_job, ref, :failed, inspect(reason)})
        end
    end
  end

  defp safe(fun, default) do
    fun.()
  rescue
    _ -> default
  catch
    _, _ -> default
  end
end
