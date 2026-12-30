defmodule DalaDev.Tui.Input do
  @moduledoc """
  Pure mapping from ExRatatui events to canonical TUI actions.

  This is a public seam for testing input normalization without ExRatatui runtime.
  """

  alias ExRatatui.Event

  @type action ::
          {:nav, :up | :down | :left | :right}
          | {:tab, :next | non_neg_integer()}
          | :enter
          | :back
          | :quit
          | :help
          | :refresh
          | :deploy
          | :stream_logs
          | :inspect
          | :clear_output
          | {:scroll, integer()}
          | {:page, :up | :down | :home | :end}
          | {:text, String.t()}
          | :delete_backward
          | :delete_forward
          | :clear_line
          | {:mouse, map()}
          | {:resize, pos_integer(), pos_integer()}
          | :ignore

  @spec normalize(term()) :: action()
  def normalize(%Event.Key{code: "c", kind: kind, modifiers: mods})
      when kind in ["press", "repeat"] do
    if "ctrl" in (mods || []), do: :quit, else: {:text, "c"}
  end

  def normalize(%Event.Key{code: "q", kind: kind}) when kind in ["press", "repeat"], do: :quit

  def normalize(%Event.Key{code: "?", kind: kind}) when kind in ["press", "repeat"], do: :help

  def normalize(%Event.Key{code: code, kind: kind}) when kind in ["press", "repeat"] do
    case code do
      "j" -> {:nav, :down}
      "down" -> {:nav, :down}
      "k" -> {:nav, :up}
      "up" -> {:nav, :up}
      "h" -> {:nav, :left}
      "left" -> {:nav, :left}
      "l" -> {:nav, :right}
      "right" -> {:nav, :right}
      "enter" -> :enter
      "esc" -> :back
      "1" -> {:tab, 0}
      "2" -> {:tab, 1}
      "3" -> {:tab, 2}
      "4" -> {:tab, 3}
      "tab" -> {:tab, :next}
      "back_tab" -> {:tab, :next}
      "r" -> :refresh
      "d" -> :deploy
      "s" -> :stream_logs
      "i" -> :inspect
      "x" -> :clear_output
      "page_up" -> {:page, :up}
      "page_down" -> {:page, :down}
      "home" -> {:page, :home}
      "end" -> {:page, :end}
      "backspace" -> :delete_backward
      "delete" -> :delete_forward
      " " -> {:text, " "}
      "space" -> {:text, " "}
      code when is_binary(code) and byte_size(code) == 1 -> {:text, code}
      _ -> :ignore
    end
  end

  def normalize(%Event.Key{code: code, kind: kind, modifiers: mods})
      when kind in ["press", "repeat"] and is_binary(code) do
    if "ctrl" in (mods || []) and code == "u" do
      :clear_line
    else
      :ignore
    end
  end

  def normalize(%Event.Mouse{kind: "down", button: "left", x: x, y: y}) do
    {:mouse, %{kind: :click, x: x, y: y}}
  end

  def normalize(%Event.Mouse{kind: "scroll_up", x: x, y: y}) do
    {:mouse, %{kind: :scroll, delta: -3, x: x, y: y}}
  end

  def normalize(%Event.Mouse{kind: "scroll_down", x: x, y: y}) do
    {:mouse, %{kind: :scroll, delta: 3, x: x, y: y}}
  end

  def normalize(%Event.Resize{width: w, height: h}) when is_integer(w) and is_integer(h) do
    {:resize, max(w, 1), max(h, 1)}
  end

  def normalize(_), do: :ignore
end
