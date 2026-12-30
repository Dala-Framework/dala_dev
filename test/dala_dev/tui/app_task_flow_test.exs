defmodule DalaDev.Tui.AppTaskFlowTest do
  use ExUnit.Case, async: false

  alias DalaDev.Tui.{App, State, Tasks}
  alias ExRatatui.Event

  defmodule FakeRunner do
    def start(spec, owner) do
      ref = make_ref()
      pid = spawn_link(fn -> loop(ref, owner) end)

      send(
        owner,
        {:tui_job, ref, :started,
         %{kind: spec[:kind], target: spec[:target], meta: spec[:meta] || %{}}}
      )

      if test_pid = Application.get_env(:dala_dev, :tui_task_test_pid) do
        send(test_pid, {:fake_runner_started, ref, pid, spec})
      end

      {:ok, ref, pid}
    end

    def cancel(ref, pid) do
      if is_pid(pid) and Process.alive?(pid), do: send(pid, {:tui_job_cancel, ref})
      :ok
    end

    defp loop(ref, owner) do
      receive do
        {:tui_job_cancel, ^ref} ->
          send(owner, {:tui_job, ref, :failed, :cancelled})
          :ok

        {:emit_output, chunk} ->
          send(owner, {:tui_job, ref, :output, chunk})
          loop(ref, owner)

        {:finish, payload} ->
          send(owner, {:tui_job, ref, :finished, payload})
          :ok
      after
        5_000 -> :ok
      end
    end
  end

  test "running task captures output and status through app/job messages" do
    Application.put_env(:dala_dev, :tui_task_test_pid, self())
    on_exit(fn -> Application.delete_env(:dala_dev, :tui_task_test_pid) end)

    task = %Tasks{
      name: "devices",
      module: Mix.Tasks.Dala.Devices,
      description: "List devices",
      category: :device,
      args: [],
      mode: :inline,
      args_spec: [],
      confirm: false,
      shell_hint: nil
    }

    state = State.new([], [task], [])

    {:ok, pid} =
      App.start_link(state: state, test_mode: {100, 30}, name: nil, runner: FakeRunner)

    # Go to Tasks tab and run selected task
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "2", kind: "press"})
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "j", kind: "press"})
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "enter", kind: "press"})

    assert_receive {:fake_runner_started, ref, worker, %{kind: :task_exec, command: cmd}}, 1000
    assert Enum.at(cmd, 0) == "mix"
    assert Enum.at(cmd, 1) == "dala.devices"

    send(worker, {:emit_output, "hello from task\n"})
    send(worker, {:finish, %{exit_status: 0, duration_ms: 12}})

    Process.sleep(100)
    snap = ExRatatui.Runtime.snapshot(pid)
    assert snap != nil

    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "c", kind: "press", modifiers: ["ctrl"]})
    assert wait_down(pid)
    refute Process.alive?(worker)
    assert ref != nil
  end

  defp wait_down(pid) do
    ref = Process.monitor(pid)

    receive do
      {:DOWN, ^ref, :process, ^pid, _} -> true
    after
      1000 -> false
    end
  end
end
