defmodule DalaDev.MCP.RuntimeTest do
  use ExUnit.Case, async: true

  alias DalaDev.MCP.Dispatcher

  test "node rpc validates required args" do
    assert {:error, err} =
             Dispatcher.call("dala_node_rpc", %{"module" => "Enum", "function" => "count"})

    assert err["error"]["id"] == "mcp.input.invalid"
  end

  test "node eval validates required args" do
    assert {:error, err} = Dispatcher.call("dala_node_eval", %{"node" => "x@127.0.0.1"})
    assert err["error"]["id"] == "mcp.input.invalid"
  end

  test "test wrapper returns unavailable for missing node/runtime" do
    # Use a non-routable node; rpc should fail with structured error.
    result =
      Dispatcher.call("dala_test_screen", %{"node" => "missing@127.0.0.1", "timeout_ms" => 100})

    assert {:error, err} = result
    assert err["ok"] == false
    assert err["error"]["id"] in ["mcp.runtime.call_failed", "mcp.runtime.unavailable"]
  end
end
