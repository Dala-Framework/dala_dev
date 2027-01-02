defmodule DalaDev.MCP.JobsTest do
  use ExUnit.Case, async: false

  alias DalaDev.MCP.Jobs

  setup do
    name = :"jobs_test_#{System.unique_integer([:positive])}"
    {:ok, _pid} = Jobs.start_link(name: name)
    %{server: name}
  end

  test "starts and completes a job", %{server: server} do
    {:ok, job} = Jobs.start(fn -> %{"hello" => "world"} end, server: server, tool: "test")
    assert job["status"] == "running"
    assert is_binary(job["id"])

    eventually(fn ->
      {:ok, status} = Jobs.status(job["id"], server: server)
      status["status"] == "completed"
    end)

    {:ok, done} = Jobs.status(job["id"], server: server)
    assert done["status"] == "completed"
    assert done["result"]["hello"] == "world"
  end

  test "cancel running job", %{server: server} do
    {:ok, job} = Jobs.start(fn -> Process.sleep(10_000) end, server: server, tool: "sleep")
    {:ok, cancelled} = Jobs.cancel(job["id"], server: server)
    assert cancelled["status"] in ["cancelled", "completed", "failed"]
  end

  test "unknown job returns not found", %{server: server} do
    assert {:error, :not_found} = Jobs.status("missing", server: server)
    assert {:error, :not_found} = Jobs.output("missing", server: server)
    assert {:error, :not_found} = Jobs.cancel("missing", server: server)
  end

  defp eventually(fun, tries \\ 50)
  defp eventually(_fun, 0), do: flunk("condition not met")

  defp eventually(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(20)
      eventually(fun, tries - 1)
    end
  end
end
