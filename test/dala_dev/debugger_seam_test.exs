defmodule DalaDev.DebuggerSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.Debugger

  setup do
    on_exit(fn -> Process.delete(:dala_debugger_rpc) end)
    :ok
  end

  test "inspect_process succeeds via injected rpc" do
    Process.put(:dala_debugger_rpc, fn node, _mod, fun, args, _timeout ->
      assert fun == :inspect_process_local
      assert args == [:self]
      {:ok, %{pid: "p", node: node}}
    end)

    assert {:ok, %{pid: "p"}} = Debugger.inspect_process(:n@h, :self)
  end

  test "inspect_process handles badrpc" do
    Process.put(:dala_debugger_rpc, fn _node, _mod, _fun, _args, _timeout ->
      {:badrpc, :timeout}
    end)

    assert {:error, %{reason: {:badrpc, :timeout}}} = Debugger.inspect_process("n@h", :self)
  end

  test "get_supervision_tree succeeds and handles badrpc" do
    Process.put(:dala_debugger_rpc, fn _node, _mod, fun, _args, _timeout ->
      assert fun == :get_supervision_tree_local
      {:ok, %{pid: "p", children: []}}
    end)

    assert {:ok, %{children: []}} = Debugger.get_supervision_tree(:n@h)
    assert {:ok, %{children: []}} = Debugger.get_supervision_tree(:n@h, timeout: 50)

    Process.put(:dala_debugger_rpc, fn _n, _m, _f, _a, _t -> {:badrpc, :nodedown} end)
    assert {:error, _} = Debugger.get_supervision_tree(:n@h)
  end

  test "eval_remote passes code and bindings through" do
    Process.put(:dala_debugger_rpc, fn _node, _mod, fun, args, _timeout ->
      assert fun == :eval_remote_local
      {:ok, {args, :result}}
    end)

    assert {:ok, {["1+1", [x: 1]], :result}} =
             Debugger.eval_remote(:n@h, "1+1", bindings: [x: 1])

    Process.put(:dala_debugger_rpc, fn _n, _m, _f, _a, _t -> {:badrpc, :nodedown} end)
    assert {:error, _} = Debugger.eval_remote(:n@h, "1+1")
  end

  test "memory_report succeeds and handles badrpc" do
    Process.put(:dala_debugger_rpc, fn _node, _mod, fun, _args, _timeout ->
      assert fun == :memory_report_local
      {:ok, %{total: "1 MB"}}
    end)

    assert {:ok, %{total: "1 MB"}} = Debugger.memory_report(:n@h)
    Process.put(:dala_debugger_rpc, fn _n, _m, _f, _a, _t -> {:badrpc, :nodedown} end)
    assert {:error, _} = Debugger.memory_report(:n@h)
  end

  test "trace_messages passes duration and timeout" do
    parent = self()

    Process.put(:dala_debugger_rpc, fn _node, _mod, fun, args, timeout ->
      assert fun == :trace_messages_local
      send(parent, {:timeout, timeout})
      assert args == [:self, 250]
      {:ok, []}
    end)

    assert {:ok, []} = Debugger.trace_messages(:n@h, :self, duration: 250)
    assert_received {:timeout, 1250}
  end

  test "local helpers: inspect self, state resolution, eval error" do
    assert {:ok, info} = Debugger.inspect_process_local(self())
    assert info.pid =~ "#PID"

    # get_process_state_local with registered name and tuple
    name = :"dala_dbg_test_#{System.unique_integer([:positive])}"
    Process.register(self(), name)

    _ = Debugger.get_process_state_local(name)
    _ = Debugger.get_process_state_local({__MODULE__, :x})
    assert Debugger.get_process_state_local(:no_such_registered_name) == nil

    assert {:error, msg} = Debugger.eval_remote_local("raise \"boom\"", [])
    assert msg =~ "boom"
  end

  test "get_supervision_tree_local returns ok map" do
    assert {:ok, result} = Debugger.get_supervision_tree_local()
    assert is_map(result)
  end
end
