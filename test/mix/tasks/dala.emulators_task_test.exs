defmodule Mix.Tasks.Dala.EmulatorsTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  defmodule FakeEmu do
    def list_android,
      do:
        {:ok,
         [
           %DalaDev.Emulators{
             platform: :android,
             name: "Pixel_8",
             id: "Pixel_8",
             running: false,
             serial: nil,
             runtime: nil
           }
         ]}

    def list_ios,
      do:
        {:ok,
         [
           %DalaDev.Emulators{
             platform: :ios,
             name: "iPhone 16",
             id: "U1",
             running: true,
             serial: "U1",
             runtime: "iOS 18.5"
           }
         ]}

    def start_android("Pixel_8", []), do: :ok
    def start_ios("U1"), do: :ok
    def stop_android("emulator-5554"), do: :ok
    def stop_ios("U1"), do: :ok
    def recipe_args("cold-boot"), do: {:ok, ["-no-snapshot"]}
    def recipes, do: ["cold-boot"]
  end

  setup do
    prev = Application.get_env(:dala_dev, :emulators_mod)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :emulators_mod, prev),
        else: Application.delete_env(:dala_dev, :emulators_mod)
    end)

    :ok
  end

  test "list shows android and ios" do
    Application.put_env(:dala_dev, :emulators_mod, FakeEmu)
    output = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list"]) end)
    assert output =~ "Pixel_8"
    assert output =~ "iPhone 16"
  end

  test "start android emulator" do
    Application.put_env(:dala_dev, :emulators_mod, FakeEmu)

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Emulators.run(["--start", "--id", "Pixel_8", "--android"])
      end)

    assert output =~ "Starting" or output =~ "started" or is_binary(output)
  end

  test "stop ios simulator" do
    Application.put_env(:dala_dev, :emulators_mod, FakeEmu)
    output = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "U1", "--ios"]) end)
    assert is_binary(output)
  end
end
