defmodule DalaDev.Tui.LayoutTest do
  use ExUnit.Case, async: true

  alias DalaDev.Tui.Layout

  test "computes normal layout" do
    layout = Layout.compute(100, 30)
    refute layout.compact?
    assert layout.nav.width > 0
    assert layout.detail.width > 0
  end

  test "compact for small terminal" do
    layout = Layout.compute(20, 5)
    assert layout.compact?
  end

  test "hit detects nav area" do
    layout = Layout.compute(100, 30)
    hit = Layout.hit(layout, 1, layout.nav.y + 1, %{nav_scroll: 0, nav_count: 10})
    assert {:nav_row, 0} = hit
  end
end
