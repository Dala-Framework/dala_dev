defmodule DalaDev.Tui.OutputBufferTest do
  use ExUnit.Case, async: true

  alias DalaDev.Tui.OutputBuffer

  test "appends and sanitizes output" do
    buf = OutputBuffer.new() |> OutputBuffer.append("hello\n\e[31mred\e[0m\r\n")
    assert buf.lines == ["hello", "red"]
  end

  test "bounds lines" do
    buf = OutputBuffer.new(max_lines: 2)
    buf = Enum.reduce(1..5, buf, fn i, acc -> OutputBuffer.append(acc, "line#{i}\n") end)
    assert buf.lines == ["line4", "line5"]
    assert buf.dropped == 3
  end

  test "scroll and follow" do
    buf = OutputBuffer.new() |> OutputBuffer.append(Enum.map_join(1..20, "\n", &"l#{&1}"))
    buf = OutputBuffer.scroll(buf, -5, 5)
    refute buf.follow
    buf = OutputBuffer.page(buf, :end, 5)
    assert buf.follow
    visible = OutputBuffer.visible(buf, 5)
    assert List.last(visible) == "l20"
  end

  test "clear keeps metadata" do
    buf =
      OutputBuffer.new(meta: %{kind: :task}) |> OutputBuffer.append("x\n") |> OutputBuffer.clear()

    assert buf.lines == []
    assert buf.meta.kind == :task
  end
end
