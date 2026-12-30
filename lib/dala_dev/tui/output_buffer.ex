defmodule DalaDev.Tui.OutputBuffer do
  @moduledoc """
  Pure bounded output buffer for task output and log streams.

  Stores sanitized lines, scroll state, follow mode, and job/stream metadata.
  """

  @default_max_lines 5000
  @default_max_bytes 1_000_000

  defstruct lines: [],
            offset: 0,
            follow: true,
            max_lines: @default_max_lines,
            max_bytes: @default_max_bytes,
            bytes: 0,
            dropped: 0,
            meta: %{},
            status: :idle

  @type t :: %__MODULE__{
          lines: [String.t()],
          offset: non_neg_integer(),
          follow: boolean(),
          max_lines: pos_integer(),
          max_bytes: pos_integer(),
          bytes: non_neg_integer(),
          dropped: non_neg_integer(),
          meta: map(),
          status: atom()
        }

  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    %__MODULE__{
      max_lines: Keyword.get(opts, :max_lines, @default_max_lines),
      max_bytes: Keyword.get(opts, :max_bytes, @default_max_bytes),
      meta: Keyword.get(opts, :meta, %{}),
      status: Keyword.get(opts, :status, :idle)
    }
  end

  @spec append(t(), iodata() | nil) :: t()
  def append(%__MODULE__{} = buf, nil), do: buf

  def append(%__MODULE__{} = buf, chunk) do
    text = chunk |> IO.iodata_to_binary() |> sanitize()
    new_lines = split_lines(text)

    Enum.reduce(new_lines, buf, fn line, acc ->
      line_bytes = byte_size(line) + 1
      lines = acc.lines ++ [line]
      bytes = acc.bytes + line_bytes
      {lines, bytes, dropped} = trim(lines, bytes, acc.max_lines, acc.max_bytes, acc.dropped)
      acc = %{acc | lines: lines, bytes: bytes, dropped: dropped}
      if acc.follow, do: pin_to_bottom(acc), else: clamp_offset(acc)
    end)
  end

  @spec clear(t()) :: t()
  def clear(%__MODULE__{} = buf) do
    %{buf | lines: [], offset: 0, follow: true, bytes: 0, dropped: 0}
  end

  @spec scroll(t(), integer(), pos_integer()) :: t()
  def scroll(%__MODULE__{} = buf, delta, viewport_height) when is_integer(delta) do
    max_offset = max(length(buf.lines) - max(viewport_height, 1), 0)
    offset = buf.offset + delta
    offset = offset |> max(0) |> min(max_offset)
    follow = offset >= max_offset
    %{buf | offset: offset, follow: follow}
  end

  @spec page(t(), :up | :down | :home | :end, pos_integer()) :: t()
  def page(buf, :up, vh), do: scroll(buf, -max(vh - 1, 1), vh)
  def page(buf, :down, vh), do: scroll(buf, max(vh - 1, 1), vh)

  def page(buf, :home, vh) do
    %{clamp_offset(%{buf | offset: 0}) | follow: false}
    |> clamp_view(vh)
  end

  def page(buf, :end, vh) do
    %{pin_to_bottom(buf) | follow: true} |> clamp_view(vh)
  end

  @spec visible(t(), pos_integer()) :: [String.t()]
  def visible(%__MODULE__{} = buf, viewport_height) do
    vh = max(viewport_height, 1)
    buf = clamp_view(buf, vh)
    Enum.slice(buf.lines, buf.offset, vh)
  end

  @spec overflow?(t(), pos_integer()) :: boolean()
  def overflow?(%__MODULE__{} = buf, viewport_height) do
    length(buf.lines) > max(viewport_height, 1)
  end

  @spec status_line(t(), pos_integer()) :: String.t()
  def status_line(%__MODULE__{} = buf, viewport_height) do
    total = length(buf.lines)
    vh = max(viewport_height, 1)

    pos =
      if total == 0,
        do: "empty",
        else: "#{min(buf.offset + 1, total)}-#{min(buf.offset + vh, total)}/#{total}"

    follow = if buf.follow, do: "follow", else: "scroll"
    dropped = if buf.dropped > 0, do: " dropped:#{buf.dropped}", else: ""
    "#{pos} #{follow}#{dropped}"
  end

  defp clamp_view(buf, vh) do
    max_offset = max(length(buf.lines) - vh, 0)
    %{buf | offset: min(max(buf.offset, 0), max_offset)}
  end

  defp pin_to_bottom(buf) do
    %{buf | offset: max(length(buf.lines) - 1, 0)}
  end

  defp clamp_offset(buf) do
    max_offset = max(length(buf.lines) - 1, 0)

    %{
      buf
      | offset: min(max(buf.offset, 0), max_offset),
        follow: buf.follow and buf.offset >= max_offset
    }
  end

  defp trim(lines, bytes, max_lines, max_bytes, dropped) do
    cond do
      (length(lines) <= max_lines and bytes <= max_bytes) or lines == [] ->
        {lines, bytes, dropped}

      true ->
        [first | rest] = lines
        trim(rest, max(bytes - byte_size(first) - 1, 0), max_lines, max_bytes, dropped + 1)
    end
  end

  @spec sanitize(String.t()) :: String.t()
  def sanitize(text) when is_binary(text) do
    text
    |> String.replace(~r/\x1b\[[0-?]*[ -\/]*[@-~]/u, "")
    |> String.replace(~r/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)?/u, "")
    |> String.replace(~r/\x1b[@-_]/u, "")
    |> String.replace("\r\n", "\n")
    |> String.replace("\r", "\n")
    |> String.replace("\t", "  ")
    |> String.replace(~r/[[:cntrl:]&&[^\n]]/u, "")
  end

  defp split_lines(""), do: []

  defp split_lines(text) do
    text
    |> String.split("\n")
    |> then(fn
      [] -> []
      lines -> if List.last(lines) == "", do: Enum.drop(lines, -1), else: lines
    end)
  end
end
