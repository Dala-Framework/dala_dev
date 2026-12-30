defmodule Mix.Tasks.Dala.EmulatorsFeaturesTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO
  alias DalaDev.Emulators

  defmodule Fake do
    def list_android, do: Process.get(:fake_list_android, {:ok, []})
    def list_ios, do: Process.get(:fake_list_ios, {:ok, []})
    def start_android(avd, extra), do: Process.get({:fake_start_android, avd, extra}, :ok)
    def start_ios(udid), do: Process.get({:fake_start_ios, udid}, :ok)
    def stop_android(serial), do: Process.get({:fake_stop_android, serial}, :ok)
    def stop_ios(udid), do: Process.get({:fake_stop_ios, udid}, :ok)
    def recipe_args("cold-boot"), do: {:ok, ["-no-snapshot"]}
    def recipe_args("bad"), do: :error
    def recipe_args(_), do: :error
    def recipes, do: ["cold-boot"]
  end

  setup do
    prev = Application.get_env(:dala_dev, :emulators_mod)
    Application.put_env(:dala_dev, :emulators_mod, Fake)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :emulators_mod, prev),
        else: Application.delete_env(:dala_dev, :emulators_mod)
    end)

    :ok
  end

  defp android(overrides \\ []) do
    struct(
      %Emulators{
        platform: :android,
        name: "Pixel_8",
        id: "Pixel_8",
        running: false,
        serial: nil,
        runtime: nil
      },
      overrides
    )
  end

  defp ios(overrides \\ []) do
    struct(
      %Emulators{
        platform: :ios,
        name: "iPhone 16",
        id: "U1",
        running: false,
        serial: "U1",
        runtime: "iOS 18"
      },
      overrides
    )
  end

  test "list android only, empty, and error" do
    Process.put(:fake_list_android, {:ok, [android(running: true, serial: "emulator-5554")]})
    Process.put(:fake_list_ios, {:ok, []})

    out = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list", "--android"]) end)
    assert out =~ "Pixel_8"
    assert out =~ "emulator-5554"

    Process.put(:fake_list_android, {:ok, []})
    out2 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list", "--android"]) end)
    assert out2 =~ "no AVDs"

    Process.put(:fake_list_android, {:error, "no emulator binary"})
    out3 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list", "--android"]) end)
    assert out3 =~ "no emulator binary"
  end

  test "list ios and error" do
    Process.put(:fake_list_ios, {:ok, [ios(running: true)]})
    out = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list", "--ios"]) end)
    assert out =~ "iPhone 16"
    assert out =~ "booted"

    Process.put(:fake_list_ios, {:error, "simctl failed"})
    out2 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--list", "--ios"]) end)
    assert out2 =~ "simctl failed"
  end

  test "start android success, running already, error, and with recipe+args" do
    Process.put(:fake_list_android, {:ok, [android()]})

    out =
      capture_io(fn ->
        Mix.Tasks.Dala.Emulators.run([
          "--start",
          "--id",
          "Pixel_8",
          "--recipe",
          "cold-boot",
          "--emulator_args",
          "-gpu \"host mode\""
        ])
      end)

    assert out =~ "Starting Android emulator"

    assert Process.get(
             {:fake_start_android, "Pixel_8", ["-no-snapshot", "-gpu", "host mode"]},
             :ok
           ) == :ok

    Process.put(:fake_list_android, {:ok, [android(running: true, serial: "emulator-5554")]})
    out2 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "Pixel_8"]) end)
    assert out2 =~ "Already running"

    Process.put(:fake_list_android, {:ok, [android()]})
    Process.put({:fake_start_android, "Pixel_8", []}, {:error, "start failed"})

    assert_raise Mix.Error, ~r/start failed/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "Pixel_8"]) end)
    end
  end

  test "start unknown recipe, unknown id, and missing id raise" do
    Process.put(:fake_list_android, {:ok, [android()]})

    assert_raise Mix.Error, ~r/Unknown recipe/, fn ->
      capture_io(fn ->
        Mix.Tasks.Dala.Emulators.run(["--start", "--id", "Pixel_8", "--recipe", "bad"])
      end)
    end

    assert_raise Mix.Error, ~r/No emulator\/simulator matched/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "NOPE"]) end)
    end

    assert_raise Mix.Error, ~r/requires --id/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start"]) end)
    end
  end

  test "start ios boot, not booted extras warning, already booted, error" do
    Process.put(:fake_list_ios, {:ok, [ios()]})

    out = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "U1"]) end)
    assert out =~ "Booting iOS simulator"

    out2 =
      capture_io(fn ->
        Mix.Tasks.Dala.Emulators.run(["--start", "--id", "U1", "--emulator_args", "-x"])
      end)

    assert out2 =~ "Booting iOS simulator"

    Process.put(:fake_list_ios, {:ok, [ios(running: true)]})
    out3 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "U1"]) end)
    assert out3 =~ "Already booted"

    Process.put(:fake_list_ios, {:ok, [ios()]})
    Process.put({:fake_start_ios, "U1"}, {:error, "boot boom"})

    assert_raise Mix.Error, ~r/boot boom/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--start", "--id", "U1"]) end)
    end
  end

  test "stop requires id or all" do
    assert_raise Mix.Error, ~r/needs either --id/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop"]) end)
    end
  end

  test "stop one android running/not-running/error, ios running/not-booted/error, unknown" do
    Process.put(:fake_list_android, {:ok, [android(running: true, serial: "emulator-5554")]})
    out = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "Pixel_8"]) end)
    assert out =~ "Stopping Android emulator"

    Process.put(:fake_list_android, {:ok, [android(running: false)]})
    out2 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "Pixel_8"]) end)
    assert out2 =~ "Not running"

    Process.put(:fake_list_android, {:ok, [android(running: true, serial: "emulator-5554")]})
    Process.put({:fake_stop_android, "emulator-5554"}, {:error, "stop boom"})

    assert_raise Mix.Error, ~r/stop boom/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "Pixel_8"]) end)
    end

    Process.put(:fake_list_ios, {:ok, [ios(running: true)]})
    out3 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "U1"]) end)
    assert out3 =~ "Shutting down iOS simulator"

    Process.put(:fake_list_ios, {:ok, [ios(running: false)]})
    out4 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "U1"]) end)
    assert out4 =~ "Not booted"

    Process.put(:fake_list_ios, {:ok, [ios(running: true)]})
    Process.put({:fake_stop_ios, "U1"}, {:error, "ios stop boom"})

    assert_raise Mix.Error, ~r/ios stop boom/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "U1"]) end)
    end

    assert_raise Mix.Error, ~r/No emulator\/simulator matched/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--id", "NOPE"]) end)
    end
  end

  test "stop all when none and when running with success/error" do
    Process.put(:fake_list_android, {:ok, []})
    Process.put(:fake_list_ios, {:ok, []})
    out = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--all"]) end)
    assert out =~ "No running"

    Process.put(:fake_list_android, {:ok, [android(running: true, serial: "emulator-5554")]})
    Process.put(:fake_list_ios, {:ok, [ios(running: true)]})
    Process.put({:fake_stop_android, "emulator-5554"}, :ok)
    Process.put({:fake_stop_ios, "U1"}, {:error, "ios fail"})

    out2 = capture_io(fn -> Mix.Tasks.Dala.Emulators.run(["--stop", "--all"]) end)
    assert out2 =~ "Stopping 2 running"
    assert out2 =~ "ios fail"
  end

  test "split_flags handles quoted args" do
    assert Mix.Tasks.Dala.Emulators.split_flags("-no-audio -gpu \"host mode\"") ==
             ["-no-audio", "-gpu", "host mode"]
  end
end
