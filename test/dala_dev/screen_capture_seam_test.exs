defmodule DalaDev.ScreenCaptureSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.{ScreenCapture, Device}

  setup do
    on_exit(fn ->
      Process.delete(:dala_screencapture_sys_cmd)
      Process.delete(:dala_screencapture_adb)
      Process.delete(:dala_screencapture_find_exe)
    end)

    :ok
  end

  test "capture android returns binary" do
    Process.put(:dala_screencapture_adb, fn "S1", ["exec-out", "screencap", "-p"], _opts ->
      {:ok, <<137, 80, 78, 71>>}
    end)

    device = %Device{platform: :android, serial: "S1"}
    assert {:ok, <<137, 80, 78, 71>>} = ScreenCapture.capture(device)
  end

  test "capture android saves to file and returns path" do
    Process.put(:dala_screencapture_adb, fn _s, _args, _opts -> {:ok, "PNGDATA"} end)

    path = Path.join(System.tmp_dir!(), "dala_cap_#{System.unique_integer([:positive])}/shot.png")
    on_exit(fn -> File.rm_rf(Path.dirname(path)) end)

    device = %Device{platform: :android, serial: "S1"}
    assert {:ok, ^path} = ScreenCapture.capture(device, save_as: path)
    assert File.read!(path) == "PNGDATA"
  end

  test "capture android handles empty screenshot and adb error" do
    Process.put(:dala_screencapture_adb, fn _s, _args, _opts -> {:ok, ""} end)
    device = %Device{platform: :android, serial: "S1"}
    assert {:error, :empty_screenshot} = ScreenCapture.capture(device)

    Process.put(:dala_screencapture_adb, fn _s, _args, _opts -> {:error, "nope"} end)
    assert {:error, {:adb_error, "nope"}} = ScreenCapture.capture(device)
  end

  test "capture ios simulator saves via xcrun simctl" do
    path = Path.join(System.tmp_dir!(), "dala_cap_sim_#{System.unique_integer([:positive])}.png")
    on_exit(fn -> File.rm(path) end)

    Process.put(:dala_screencapture_sys_cmd, fn "xcrun", args, _opts ->
      File.write!(List.last(args), "SIMPNG")
      {"", 0}
    end)

    device = %Device{platform: :ios, type: :simulator, serial: "UDID"}
    assert {:ok, ^path} = ScreenCapture.capture(device, save_as: path)
    assert File.read!(path) == "SIMPNG"
  end

  test "capture ios simulator returns binary when no save_as" do
    Process.put(:dala_screencapture_sys_cmd, fn "xcrun", args, _opts ->
      File.write!(List.last(args), "SIMPNG")
      {"", 0}
    end)

    device = %Device{platform: :ios, type: :simulator, serial: "UDID"}
    assert {:ok, "SIMPNG"} = ScreenCapture.capture(device)
  end

  test "capture ios simulator error branches" do
    Process.put(:dala_screencapture_sys_cmd, fn "xcrun", _args, _opts -> {"sim fail", 1} end)
    device = %Device{platform: :ios, type: :simulator, serial: "UDID"}
    assert {:error, {:simctl_error, "sim fail"}} = ScreenCapture.capture(device)
  end

  test "capture ios physical errors when idevicescreenshot missing" do
    Process.put(:dala_screencapture_find_exe, fn "idevicescreenshot" -> nil end)
    device = %Device{platform: :ios, type: :physical, serial: "UDID"}
    assert {:error, :idevicescreenshot_not_found} = ScreenCapture.capture(device)
  end

  test "capture ios physical succeeds/fails with idevicescreenshot" do
    Process.put(:dala_screencapture_find_exe, fn "idevicescreenshot" ->
      "/usr/bin/idevicescreenshot"
    end)

    path = Path.join(System.tmp_dir!(), "dala_cap_phys_#{System.unique_integer([:positive])}.png")
    on_exit(fn -> File.rm(path) end)

    Process.put(:dala_screencapture_sys_cmd, fn "idevicescreenshot", args, _opts ->
      File.write!(List.last(args), "PHYSPNG")
      {"", 0}
    end)

    device = %Device{platform: :ios, type: :physical, serial: "UDID"}
    assert {:ok, ^path} = ScreenCapture.capture(device, save_as: path)

    Process.put(:dala_screencapture_sys_cmd, fn "idevicescreenshot", _args, _opts ->
      {"fail", 1}
    end)

    assert {:error, {:idevice_error, "fail"}} = ScreenCapture.capture(device)
  end

  test "record ios physical missing and success" do
    device = %Device{platform: :ios, type: :physical, serial: "UDID"}
    Process.put(:dala_screencapture_find_exe, fn _ -> nil end)
    assert {:error, :idevicerecord_not_found} = ScreenCapture.record(device)

    Process.put(:dala_screencapture_find_exe, fn _ -> "/usr/bin/idevicerecord" end)

    Process.put(:dala_screencapture_sys_cmd, fn "idevicerecord", args, _opts ->
      File.write!(List.last(args), "MP4")
      {"", 0}
    end)

    path = Path.join(System.tmp_dir!(), "dala_rec_phys_#{System.unique_integer([:positive])}.mp4")
    on_exit(fn -> File.rm(path) end)
    assert {:ok, ^path} = ScreenCapture.record(device, save_as: path, duration: 5)
    assert File.read!(path) == "MP4"
  end
end
