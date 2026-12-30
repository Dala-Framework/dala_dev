defmodule DalaDev.Tui.Layout do
  @moduledoc """
  Pure layout and hit-testing for the TUI.

  Shared by rendering and mouse interaction.
  """

  alias ExRatatui.Layout
  alias ExRatatui.Layout.Rect

  @type t :: %{
          area: Rect.t(),
          header: Rect.t(),
          body: Rect.t(),
          nav: Rect.t(),
          detail: Rect.t(),
          status: Rect.t(),
          footer: Rect.t(),
          compact?: boolean()
        }

  @spec compute(pos_integer(), pos_integer()) :: t()
  def compute(width, height) do
    area = %Rect{x: 0, y: 0, width: max(width, 1), height: max(height, 1)}

    if width < 50 or height < 10 do
      %{
        area: area,
        header: area,
        body: area,
        nav: area,
        detail: area,
        status: area,
        footer: area,
        compact?: true
      }
    else
      [header, body, status, footer] =
        Layout.split(area, :vertical, [
          {:length, 3},
          {:min, 0},
          {:length, 1},
          {:length, 3}
        ])

      [nav, detail] =
        Layout.split(body, :horizontal, [
          {:percentage, 30},
          {:percentage, 70}
        ])

      %{
        area: area,
        header: header,
        body: body,
        nav: nav,
        detail: detail,
        status: status,
        footer: footer,
        compact?: false
      }
    end
  end

  @spec hit(t(), integer(), integer(), map()) :: map() | :none
  def hit(%{compact?: true}, _x, _y, _ctx), do: :none

  def hit(layout, x, y, ctx) do
    cond do
      inside?(layout.nav, x, y) ->
        row = y - layout.nav.y - 1
        {:nav_row, row_to_index(row, ctx[:nav_scroll] || 0, ctx[:nav_count] || 0)}

      inside?(layout.detail, x, y) ->
        row = y - layout.detail.y - 1
        {:detail_row, row_to_index(row, ctx[:detail_scroll] || 0, ctx[:detail_count] || 0)}

      inside?(layout.status, x, y) ->
        tab = hit_tab(layout.status, x, ctx[:tabs] || [])
        if tab, do: {:tab, tab}, else: :none

      true ->
        :none
    end
  end

  defp row_to_index(row, scroll, count) when row >= 0 do
    idx = scroll + row
    if idx < count, do: idx, else: -1
  end

  defp row_to_index(_row, _scroll, _count), do: -1

  defp hit_tab(_rect, _x, []), do: nil

  defp hit_tab(rect, x, tabs) do
    # Approximate: tabs rendered as "1:Devices 2:Tasks 3:Output 4:Debug"
    # find by rough segment width
    rel = x - rect.x
    idx = div(max(rel, 0), max(div(rect.width, max(length(tabs), 1)), 1))
    Enum.at(tabs, idx)
  end

  @spec inside?(Rect.t(), integer(), integer()) :: boolean()
  def inside?(%Rect{x: rx, y: ry, width: w, height: h}, x, y) do
    x >= rx and x < rx + w and y >= ry and y < ry + h
  end
end
