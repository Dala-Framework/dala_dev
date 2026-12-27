defmodule DalaDev.DoctorTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  test "run/1 prints doctor sections" do
    output =
      capture_io(fn ->
        try do
          DalaDev.Doctor.run([])
        rescue
          _ -> :ok
        end
      end)

    assert output =~ "Dala Doctor"
    assert output =~ "Tools"
    assert output =~ "Project"
  end
end
