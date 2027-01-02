defmodule DalaDev.MCP.Jobs do
  @moduledoc """
  In-memory background job manager for long-running/streaming MCP tool calls.
  """

  use GenServer

  @name __MODULE__
  @max_output 200

  @type job_status :: :running | :completed | :failed | :cancelled

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, @name))
  end

  @impl true
  def init(_opts) do
    {:ok, %{jobs: %{}, refs: %{}}}
  end

  @spec start((-> term()), keyword()) :: {:ok, map()} | {:error, term()}
  def start(fun, opts \\ []) when is_function(fun, 0) do
    ensure_started()
    GenServer.call(server(opts), {:start, fun, opts})
  end

  @spec status(String.t(), keyword()) :: {:ok, map()} | {:error, :not_found}
  def status(job_id, opts \\ []) do
    ensure_started()
    GenServer.call(server(opts), {:status, job_id})
  end

  @spec output(String.t(), keyword()) :: {:ok, map()} | {:error, :not_found}
  def output(job_id, opts \\ []) do
    ensure_started()
    GenServer.call(server(opts), {:output, job_id})
  end

  @spec cancel(String.t(), keyword()) :: {:ok, map()} | {:error, :not_found}
  def cancel(job_id, opts \\ []) do
    ensure_started()
    GenServer.call(server(opts), {:cancel, job_id})
  end

  @spec list(keyword()) :: [map()]
  def list(opts \\ []) do
    ensure_started()
    GenServer.call(server(opts), :list)
  end

  @impl true
  def handle_call({:start, fun, opts}, _from, state) do
    id = job_id()
    tool = Keyword.get(opts, :tool)
    meta = Keyword.get(opts, :meta, %{})

    task =
      Task.async(fn ->
        try do
          {:ok, fun.()}
        rescue
          e -> {:error, Exception.format(:error, e, __STACKTRACE__)}
        catch
          kind, reason -> {:error, Exception.format(kind, reason, __STACKTRACE__)}
        end
      end)

    job = %{
      id: id,
      tool: tool,
      status: :running,
      output: [],
      result: nil,
      error: nil,
      started_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      finished_at: nil,
      meta: meta,
      task_pid: task.pid,
      task_ref: task.ref
    }

    state = put_in(state.jobs[id], job)
    state = put_in(state.refs[task.ref], id)
    {:reply, {:ok, public(job)}, state}
  end

  def handle_call({:status, id}, _from, state) do
    case Map.fetch(state.jobs, id) do
      {:ok, job} -> {:reply, {:ok, public(job)}, state}
      :error -> {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call({:output, id}, _from, state) do
    case Map.fetch(state.jobs, id) do
      {:ok, job} ->
        {:reply, {:ok, Map.take(public(job), ["id", "status", "output", "result", "error"])},
         state}

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call({:cancel, id}, _from, state) do
    case Map.fetch(state.jobs, id) do
      {:ok, %{status: :running} = job} ->
        Process.exit(job.task_pid, :kill)
        job = %{job | status: :cancelled, finished_at: now(), error: "cancelled"}
        {:reply, {:ok, public(job)}, put_in(state.jobs[id], job)}

      {:ok, job} ->
        {:reply, {:ok, public(job)}, state}

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call(:list, _from, state) do
    jobs = state.jobs |> Map.values() |> Enum.sort_by(& &1.started_at) |> Enum.map(&public/1)
    {:reply, jobs, state}
  end

  @impl true
  def handle_info({ref, result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    state = finish_job(state, ref, result)
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    state = finish_job(state, ref, {:error, inspect(reason)})
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp finish_job(state, ref, result) do
    case Map.pop(state.refs, ref) do
      {nil, _refs} ->
        state

      {id, refs} ->
        state = %{state | refs: refs}

        case Map.fetch(state.jobs, id) do
          {:ok, %{status: :running} = job} ->
            job =
              case result do
                {:ok, value} ->
                  %{
                    job
                    | status: :completed,
                      result: value,
                      finished_at: now(),
                      output: append_output(job.output, value)
                  }

                {:error, err} ->
                  %{job | status: :failed, error: err, finished_at: now()}
              end

            put_in(state.jobs[id], job)

          _ ->
            state
        end
    end
  end

  defp append_output(output, value) do
    (output ++ [summarize(value)])
    |> Enum.take(-@max_output)
  end

  defp summarize(value) when is_binary(value), do: value
  defp summarize(value), do: inspect(value, limit: 20, printable_limit: 500)

  defp public(job) do
    %{
      "id" => job.id,
      "tool" => job.tool,
      "status" => Atom.to_string(job.status),
      "output" => Enum.map(job.output, &to_string/1),
      "result" => DalaDev.MCP.Result.normalize(job.result),
      "error" => job.error,
      "started_at" => job.started_at,
      "finished_at" => job.finished_at,
      "meta" => DalaDev.MCP.Result.normalize(job.meta || %{})
    }
  end

  @doc false
  def ensure_started do
    case Process.whereis(@name) do
      nil ->
        case start_link() do
          {:ok, _pid} -> :ok
          {:error, {:already_started, _pid}} -> :ok
        end

      _pid ->
        :ok
    end
  end

  defp server(opts), do: Keyword.get(opts, :server, @name)
  defp job_id, do: "job_" <> Integer.to_string(System.unique_integer([:positive]))
  defp now, do: DateTime.utc_now() |> DateTime.to_iso8601()
end
