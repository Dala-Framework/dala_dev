defmodule DalaDev.Server.LayoutsTest do
  use ExUnit.Case, async: true

  defp render(fun, assigns) do
    assigns
    |> fun.()
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  test "root/1 renders shell html" do
    html = render(&DalaDev.Server.Layouts.root/1, %{inner_content: "HELLO"})
    assert html =~ "<!DOCTYPE html>"
    assert html =~ "Dala Dev"
    assert html =~ "HELLO"
    assert html =~ "liveSocket"
  end

  test "app/1 renders inner content" do
    html = render(&DalaDev.Server.Layouts.app/1, %{inner_content: "INNER"})
    assert html =~ "INNER"
  end
end
