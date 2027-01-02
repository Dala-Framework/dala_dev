defmodule DalaDev.MCP.HttpPlugTest do
  use ExUnit.Case, async: false

  @moduletag :server

  test "POST /mcp handles tools/list" do
    if Code.ensure_loaded?(Plug.Test) and Code.ensure_loaded?(DalaDev.Server.MCPPlug) do
      conn =
        Plug.Test.conn(
          :post,
          "/mcp",
          JSON.encode!(%{
            "jsonrpc" => "2.0",
            "id" => 1,
            "method" => "tools/list",
            "params" => %{}
          })
        )
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> DalaDev.Server.MCPPlug.call([])

      assert conn.status == 200
      body = JSON.decode!(conn.resp_body)
      assert is_list(body["result"]["tools"])
    else
      :ok
    end
  end
end
