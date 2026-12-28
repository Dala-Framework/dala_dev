defmodule DalaDev.Server.ElixirLogBufferTest do
  use ExUnit.Case, async: false

  alias DalaDev.Server.ElixirLogBuffer

  setup do
    start_supervised!(ElixirLogBuffer)
    :ok
  end

  test "push/get/clear work" do
    assert ElixirLogBuffer.get() == []

    ElixirLogBuffer.push(%{msg: "one"})
    ElixirLogBuffer.push(%{msg: "two"})
    Process.sleep(10)

    assert [%{msg: "two"}, %{msg: "one"}] = ElixirLogBuffer.get()

    ElixirLogBuffer.clear()
    Process.sleep(10)
    assert ElixirLogBuffer.get() == []
  end

  test "keeps only latest 200 entries" do
    for i <- 1..210 do
      ElixirLogBuffer.push(%{i: i})
    end

    Process.sleep(10)
    lines = ElixirLogBuffer.get()
    assert length(lines) == 200
    assert hd(lines).i == 210
    assert List.last(lines).i == 11
  end
end
