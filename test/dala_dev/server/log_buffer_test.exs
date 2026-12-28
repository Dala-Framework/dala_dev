defmodule DalaDev.Server.LogBufferTest do
  use ExUnit.Case, async: false

  setup do
    start_supervised!(DalaDev.Server.LogBuffer)
    :ok
  end

  test "starts empty" do
    assert [] = DalaDev.Server.LogBuffer.get()
  end

  test "pushes lines and returns them newest-first" do
    DalaDev.Server.LogBuffer.push(%{line: "first"})
    DalaDev.Server.LogBuffer.push(%{line: "second"})
    # casts are async — wait for the buffer to process both
    wait_until(fn -> length(DalaDev.Server.LogBuffer.get()) == 2 end)

    [%{line: "second"}, %{line: "first"}] = DalaDev.Server.LogBuffer.get()
  end

  test "clears all lines" do
    DalaDev.Server.LogBuffer.push(%{line: "x"})
    wait_until(fn -> DalaDev.Server.LogBuffer.get() != [] end)

    DalaDev.Server.LogBuffer.clear()
    wait_until(fn -> DalaDev.Server.LogBuffer.get() == [] end)
    assert [] = DalaDev.Server.LogBuffer.get()
  end

  test "preserves target labels and can filter by serial" do
    DalaDev.Server.LogBuffer.push(%{serial: "A", message: "from A"})
    DalaDev.Server.LogBuffer.push(%{serial: "B", message: "from B"})
    wait_until(fn -> length(DalaDev.Server.LogBuffer.get()) == 2 end)

    assert [%{serial: "B", message: "from B"}] = DalaDev.Server.LogBuffer.get(serial: "B")
    assert length(DalaDev.Server.LogBuffer.get(serial: "A")) == 1
  end

  defp wait_until(fun, tries \\ 50)

  defp wait_until(_fun, 0), do: flunk("condition not met")

  defp wait_until(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, tries - 1)
    end
  end
end

