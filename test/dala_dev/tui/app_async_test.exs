defmodule DalaDev.Tui.AppAsyncTest do
  use ExUnit.Case, async: false

  alias DalaDev.Tui.{App, State}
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

      if test_pid = Application.get_env(:dala_dev, :tui_test_pid) do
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

        :finish ->
          send(owner, {:tui_job, ref, :finished, %{kind: :fake}})
          :ok
      after
        5_000 -> :ok
      end
    end
  end

  test "slow job does not block key handling and quit shuts runner down" do
    Application.put_env(:dala_dev, :tui_test_pid, self())
    on_exit(fn -> Application.delete_env(:dala_dev, :tui_test_pid) end)

    state = State.new([], [], [])

    {:ok, pid} =
      App.start_link(
        state: state,
        test_mode: {80, 24},
        name: nil,
        runner: FakeRunner
      )

    # trigger refresh (starts fake slow job)
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "r", kind: "press"})
    assert_receive {:fake_runner_started, ref, worker, %{kind: :refresh}}, 1000
    assert Process.alive?(pid)
    assert Process.alive?(worker)

    # app still handles further input while job is running
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "?", kind: "press"})
    assert Process.alive?(pid)

    # quit should stop app (Ctrl+C quits even in help/modal)
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "c", kind: "press", modifiers: ["ctrl"]})
    assert wait_down(pid)

    refute Process.alive?(worker)
    assert ref != nil
  end

  test "mount is non-blocking when initial refresh is slow" do
    Application.put_env(:dala_dev, :tui_test_pid, self())
    on_exit(fn -> Application.delete_env(:dala_dev, :tui_test_pid) end)

    {:ok, pid} = App.start_link(test_mode: {80, 24}, name: nil, runner: FakeRunner)

    assert Process.alive?(pid)
    assert_receive {:fake_runner_started, _ref, _worker, %{kind: :refresh}}, 1000

    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "c", kind: "press", modifiers: ["ctrl"]})
    assert wait_down(pid)
  end

  test "resize event updates runtime without crashing" do
    {:ok, pid} =
      App.start_link(
        state: State.new([], [], []),
        test_mode: {80, 24},
        name: nil,
        runner: FakeRunner
      )

    ExRatatui.Runtime.inject_event(pid, %Event.Resize{width: 60, height: 12})
    ExRatatui.Runtime.inject_event(pid, %Event.Key{code: "c", kind: "press", modifiers: ["ctrl"]})
    assert wait_down(pid)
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
