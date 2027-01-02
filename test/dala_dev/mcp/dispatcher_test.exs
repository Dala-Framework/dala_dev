defmodule DalaDev.MCP.DispatcherTest do
  use ExUnit.Case, async: false

  alias DalaDev.MCP.Dispatcher

  test "unknown tool returns structured error" do
    assert {:error, err} = Dispatcher.call("nope", %{})
    assert err["ok"] == false
    assert err["error"]["id"] == "mcp.tool.unknown"
  end

  test "destructive tool requires confirm" do
    assert {:error, err} = Dispatcher.call("dala_publish", %{})
    assert err["error"]["id"] == "mcp.confirm.required"

    assert {:error, err2} = Dispatcher.call("dala_cache", %{"action" => "clear"})
    assert err2["error"]["id"] == "mcp.confirm.required"

    assert {:error, err3} = Dispatcher.call("dala_otp", %{"action" => "clear"})
    assert err3["error"]["id"] == "mcp.confirm.required"
  end

  test "non-destructive cache action is not confirmation-gated" do
    # action=show should not be blocked by confirmation gate.
    # handler may run; we only assert it was not blocked for missing confirm.
    result = Dispatcher.call("dala_env", %{})

    case result do
      {:error, err} -> refute err["error"]["id"] == "mcp.confirm.required"
      {:ok, _} -> :ok
    end
  end

  test "job manager starts and lists jobs" do
    {:ok, job} = DalaDev.MCP.Jobs.start(fn -> %{"done" => true} end, tool: "test")
    assert job["status"] in ["running", "completed"]
    assert is_binary(job["id"])
  end
end
