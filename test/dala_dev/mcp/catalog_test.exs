defmodule DalaDev.MCP.CatalogTest do
  use ExUnit.Case, async: true

  alias DalaDev.MCP.Catalog

  test "catalog maps one tool per existing mix dala.* command" do
    task_commands =
      Path.wildcard("lib/mix/tasks/dala.*.ex")
      |> Enum.map(fn path ->
        path
        |> Path.basename(".ex")
        |> String.replace_prefix("dala.", "dala.")
        |> then(fn "dala." <> rest -> rest end)
      end)
      |> Enum.sort()

    catalog_commands =
      Catalog.tools()
      |> Enum.filter(&(&1.group == :command))
      |> Enum.map(& &1.command)
      |> Enum.uniq()
      |> Enum.sort()

    assert catalog_commands == task_commands
  end

  test "all tools have names, descriptions, and schemas" do
    Enum.each(Catalog.tools(), fn tool ->
      assert is_binary(tool.name)
      assert String.starts_with?(tool.name, "dala_")
      assert is_binary(tool.description)
      assert is_map(tool.input_schema)
      assert is_function(tool.handler, 1)
      assert tool.mode in [:sync, :job]
      assert tool.safety in [:normal, :confirm]
    end)
  end

  test "destructive actions are gated" do
    names =
      Catalog.tools()
      |> Enum.filter(&(&1.safety == :confirm))
      |> Enum.map(& &1.name)
      |> Enum.sort()

    assert "dala_publish" in names
    assert "dala_publish_android" in names
    assert "dala_provision" in names
    assert "dala_reset" in names
    assert "dala_cache" in names
  end

  test "runtime and job tools are present" do
    names = Catalog.tools() |> Enum.map(& &1.name)
    assert "dala_node_connect" in names
    assert "dala_node_rpc" in names
    assert "dala_test_screen" in names
    assert "dala_job_status" in names
    assert "dala_job_cancel" in names
  end
end
