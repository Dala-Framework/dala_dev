defmodule DalaDev.BenchmarkTest do
  use ExUnit.Case, async: false

  alias DalaDev.Benchmark

  describe "measure/3" do
    test "measures wall time" do
      {:ok, _result, stats} = Benchmark.measure(Node.self(), fn -> :timer.sleep(10) end)
      assert stats.wall_time > 0
    end
  end

  describe "resolve_node/1" do
    test "maps :all_nodes to local node" do
      assert Benchmark.resolve_node(:all_nodes) == Node.self()
    end

    test "passes through atom nodes" do
      assert Benchmark.resolve_node(:some@host) == :"some@host"
    end
  end
end
