defmodule DalaDev.Tui.InputTest do
  use ExUnit.Case, async: true

  alias DalaDev.Tui.Input
  alias ExRatatui.Event

  test "maps navigation keys" do
    assert Input.normalize(%Event.Key{code: "j", kind: "press"}) == {:nav, :down}
    assert Input.normalize(%Event.Key{code: "k", kind: "press"}) == {:nav, :up}
    assert Input.normalize(%Event.Key{code: "down", kind: "press"}) == {:nav, :down}
    assert Input.normalize(%Event.Key{code: "up", kind: "press"}) == {:nav, :up}
  end

  test "maps actions and quit" do
    assert Input.normalize(%Event.Key{code: "q", kind: "press"}) == :quit
    assert Input.normalize(%Event.Key{code: "r", kind: "press"}) == :refresh
    assert Input.normalize(%Event.Key{code: "enter", kind: "press"}) == :enter
    assert Input.normalize(%Event.Key{code: "esc", kind: "press"}) == :back
  end

  test "maps ctrl+c to quit" do
    assert Input.normalize(%Event.Key{code: "c", kind: "press", modifiers: ["ctrl"]}) == :quit
  end

  test "maps mouse scroll and click" do
    assert Input.normalize(%Event.Mouse{kind: "scroll_down", x: 1, y: 2, button: ""}) ==
             {:mouse, %{kind: :scroll, delta: 3, x: 1, y: 2}}

    assert Input.normalize(%Event.Mouse{kind: "down", button: "left", x: 3, y: 4}) ==
             {:mouse, %{kind: :click, x: 3, y: 4}}
  end

  test "maps resize" do
    assert Input.normalize(%Event.Resize{width: 80, height: 24}) == {:resize, 80, 24}
  end

  test "unknown event is ignored" do
    assert Input.normalize(%Event.Mouse{}) == :ignore
    assert Input.normalize(:nope) == :ignore
  end
end
