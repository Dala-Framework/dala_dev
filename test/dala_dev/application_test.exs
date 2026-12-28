defmodule DalaDev.ApplicationTest do
  use ExUnit.Case, async: false

  test "start/2 returns supervisor pid (or already started)" do
    case DalaDev.Application.start(:normal, []) do
      {:ok, pid} ->
        assert is_pid(pid)
        Supervisor.stop(pid)

      {:error, {:already_started, pid}} ->
        assert is_pid(pid)
    end
  end
end
