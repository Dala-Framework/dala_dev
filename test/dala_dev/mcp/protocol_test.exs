defmodule DalaDev.MCP.ProtocolTest do
  use ExUnit.Case, async: false

  alias DalaDev.MCP.Protocol

  test "initialize returns server capabilities" do
    msg = %{"jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => %{}}
    resp = Protocol.handle_message(msg)

    assert resp["id"] == 1
    assert resp["result"]["protocolVersion"] == "2024-11-05"
    assert resp["result"]["capabilities"]["tools"]["listChanged"] == false
    assert resp["result"]["serverInfo"]["name"] == "dala_dev_mcp"
  end

  test "tools/list returns tool catalog" do
    msg = %{"jsonrpc" => "2.0", "id" => 2, "method" => "tools/list", "params" => %{}}
    resp = Protocol.handle_message(msg)
    tools = resp["result"]["tools"]

    assert is_list(tools)
    assert Enum.any?(tools, &(&1["name"] == "dala_devices"))
    assert Enum.all?(tools, &is_binary(&1["name"]))
    assert Enum.all?(tools, &is_map(&1["inputSchema"]))
  end

  test "tools/call invokes a bounded tool" do
    msg = %{
      "jsonrpc" => "2.0",
      "id" => 3,
      "method" => "tools/call",
      "params" => %{"name" => "dala_node_status", "arguments" => %{}}
    }

    resp = Protocol.handle_message(msg)
    assert resp["id"] == 3
    result = resp["result"]["structuredContent"]
    assert result["ok"] == true
    assert is_boolean(result["data"]["alive"])
  end

  test "unknown method returns JSON-RPC error" do
    msg = %{"jsonrpc" => "2.0", "id" => 9, "method" => "nope", "params" => %{}}
    resp = Protocol.handle_message(msg)
    assert resp["error"]["code"] == -32601
  end

  test "handle_json parses line-delimited json" do
    line = JSON.encode!(%{"jsonrpc" => "2.0", "id" => "x", "method" => "ping"})
    resp = line |> Protocol.handle_json() |> JSON.decode!()
    assert resp["id"] == "x"
    assert resp["result"] == %{}
  end
end
