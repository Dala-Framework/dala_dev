defmodule DalaDev.DebuggerTest do
  use ExUnit.Case, async: false

  alias DalaDev.Debugger

  describe "inspect_process_local/1" do
    test "returns error for non-existent process" do
      # Use a process that definitely doesn't exist;
      # We can't easily create a fake PID, so test with a dead process;
      pid = spawn(fn -> :ok end)
      # Give it time to die;
      Process.sleep(10)

      case Debugger.inspect_process_local(pid) do
        {:error, :process_not_found} -> :ok
        # Any error is fine;
        {:error, _} -> :ok
        other -> flunk("Expected error, got: #{inspect(other)}")
      end
    end
  end

  describe "eval_remote_local/2" do
    test "evaluates simple expression" do
      case Debugger.eval_remote_local("1 + 1", []) do
        {:ok, 2} -> :ok
        other -> flunk("Expected 2, got: #{inspect(other)}")
      end
    end

    test "evaluates Enum operation" do
      case Debugger.eval_remote_local("Enum.map(1..3, &(&1 * 2))", []) do
        {:ok, [2, 4, 6]} -> :ok
        other -> flunk("Expected [2, 4, 6], got: #{inspect(other)}")
      end
    end
  end

  describe "memory_report_local/0" do
    test "generates memory report" do
      local = Node.self()
      assert {:ok, report} = Debugger.memory_report_local()

      # Full documented shape: per-area formatted strings + raw keyword list
      assert %{
               node: ^local,
               total: _,
               processes: _,
               system: _,
               atom: _,
               binary: _,
               code: _,
               ets: _,
               raw: _
             } = report
    end
  end

  describe "resolve_target/1" do
    test "resolves node atom and string" do
      assert {:ok, :foo@host} = Debugger.resolve_target(:foo@host)
      assert {:ok, :bar@host} = Debugger.resolve_target("bar@host")
    end

    test "returns actionable error for missing target" do
      assert {:error, msg} = Debugger.resolve_target(nil)
      assert msg =~ "No debug target selected"
    end

    test "returns actionable error for device without node" do
      device = %DalaDev.Device{platform: :android, serial: "ABC", name: "Pixel"}
      assert {:error, msg} = Debugger.resolve_target(device)
      assert msg =~ "no connected node"
    end
  end

  describe "bounded rpc errors" do
    test "returns target-labeled error on rpc failure" do
      assert {:error, %{target: :"missing@127.0.0.1", reason: {:badrpc, _}, message: msg}} =
               Debugger.memory_report(:"missing@127.0.0.1", timeout: 0)

      assert msg =~ "RPC failed"
      assert msg =~ "missing@127.0.0.1"
    end
  end
end
