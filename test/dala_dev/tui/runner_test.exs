defmodule DalaDev.Tui.RunnerTest do
  use ExUnit.Case, async: true

  alias DalaDev.Tui.Runner

  test "task_exec runs command and sends finished message" do
    {:ok, ref, pid} =
      Runner.start(%{kind: :task_exec, command: ["mix", "--version"], cwd: File.cwd!()}, self())

    assert is_reference(ref)
    assert is_pid(pid)

    assert_receive {:tui_job, ^ref, :started, %{kind: :task_exec}}, 1000
    deadline = System.monotonic_time(:millisecond) + 5000
    result = wait_for_finish(ref, deadline)

    assert match?({:finished, %{exit_status: 0}}, result) or
             match?({:finished, %{exit_status: _}}, result)
  end

  test "unknown job kind with fun returns finished" do
    {:ok, ref, _pid} = Runner.start(%{kind: :custom, fun: fn -> %{ok: true} end}, self())
    assert_receive {:tui_job, ^ref, :started, %{kind: :custom}}, 1000
    assert_receive {:tui_job, ^ref, :finished, %{ok: true}}, 1000
  end

  test "raised job returns failed" do
    {:ok, ref, _pid} = Runner.start(%{kind: :custom, fun: fn -> raise "boom" end}, self())
    assert_receive {:tui_job, ^ref, :started, %{kind: :custom}}, 1000
    assert_receive {:tui_job, ^ref, :failed, "boom"}, 1000
  end

  test "cancel stops long running command and worker exits" do
    {:ok, ref, pid} =
      Runner.start(%{kind: :task_exec, command: ["sleep", "5"], cwd: File.cwd!()}, self())

    assert_receive {:tui_job, ^ref, :started, %{kind: :task_exec}}, 1000
    mref = Process.monitor(pid)
    Runner.cancel(ref, pid)
    assert_receive {:tui_job, ^ref, :failed, :cancelled}, 2000
    assert_receive {:DOWN, ^mref, :process, ^pid, _reason}, 2000
  end

  test "streams output and captures non-zero exit status" do
    {:ok, ref, _pid} =
      Runner.start(
        %{kind: :task_exec, command: ["/bin/sh", "-c", "echo hello; exit 7"], cwd: File.cwd!()},
        self()
      )

    assert_receive {:tui_job, ^ref, :started, %{kind: :task_exec}}, 1000
    {output, status} = collect_until_done(ref)
    assert output =~ "hello"
    assert status == 7
  end

  test "missing executable reports spawn failure" do
    {:ok, ref, _pid} =
      Runner.start(
        %{kind: :task_exec, command: ["/nope/definitely-missing", "--x"], cwd: File.cwd!()},
        self()
      )

    assert_receive {:tui_job, ^ref, :started, %{kind: :task_exec}}, 1000
    assert_receive {:tui_job, ^ref, :failed, reason}, 2000
    assert inspect(reason) =~ "no such file" or inspect(reason) =~ "enoent" or is_binary(reason)
  end

  test "refresh job collects devices and remotes with per-node failures" do
    {:ok, ref, _pid} =
      Runner.start(
        %{
          kind: :refresh,
          devices_fun: fn -> [:dev] end,
          nodes_fun: fn -> [:ok@node, :bad@node] end,
          query_fun: fn
            :ok@node -> %{node: :ok@node, version: "1.0"}
            :bad@node -> raise "boom"
          end
        },
        self()
      )

    assert_receive {:tui_job, ^ref, :started, %{kind: :refresh}}, 1000

    assert_receive {:tui_job, ^ref, :finished,
                    %{kind: :refresh, devices: [:dev], remotes: remotes}},
                   1000

    assert Enum.any?(remotes, &(&1[:node] == :ok@node or &1.node == :ok@node))
    assert Enum.any?(remotes, &(&1[:node] == :bad@node or &1.node == :bad@node))
  end

  test "inspect job captures query failure safely" do
    {:ok, ref, _pid} =
      Runner.start(
        %{kind: :inspect_remote, node: :bad@node, query_fun: fn _ -> raise "nope" end},
        self()
      )

    assert_receive {:tui_job, ^ref, :started, %{kind: :inspect_remote}}, 1000
    assert_receive {:tui_job, ^ref, :finished, %{kind: :inspect_remote, remote: remote}}, 1000
    assert remote.node == :bad@node
    assert remote.error =~ "failed" or remote.error =~ "nope"
  end

  defp wait_for_finish(ref, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {:tui_job, ^ref, :output, _} -> wait_for_finish(ref, deadline)
      {:tui_job, ^ref, :finished, payload} -> {:finished, payload}
      {:tui_job, ^ref, :failed, reason} -> {:failed, reason}
    after
      remaining -> :timeout
    end
  end

  defp collect_until_done(ref, output \\ "") do
    receive do
      {:tui_job, ^ref, :output, chunk} ->
        collect_until_done(ref, output <> IO.iodata_to_binary(chunk))

      {:tui_job, ^ref, :finished, %{exit_status: status}} ->
        {output, status}

      {:tui_job, ^ref, :failed, reason} ->
        {output, {:failed, reason}}
    after
      3000 -> {output, :timeout}
    end
  end
end
