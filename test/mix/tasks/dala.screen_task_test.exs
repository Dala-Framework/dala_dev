defmodule Mix.Tasks.Dala.ScreenTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :screen_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :screen_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :screen_task_hooks)
    end)

    :ok
  end

  test "run/1 --list shows devices" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      list_android: fn -> [%{name: "Pixel", serial: "emu-1"}] end,
      list_ios: fn -> [] end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--list"]) end)
    assert output =~ "Android: Pixel (emu-1)"
  end

  test "run/1 --capture saves screenshot" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      capture: fn _device, opts -> {:ok, Keyword.fetch!(opts, :save_as)} end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Screen.run(["--capture", "--node", "emu-1", "--save-as", "/tmp/s.png"])
      end)

    assert output =~ "Screenshot saved to: /tmp/s.png"
  end

  test "run/1 --baseline saves baseline" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      save_baseline: fn _device, "home" -> {:ok, "/tmp/home.png"} end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--baseline", "home", "--node", "emu-1"]) end)

    assert output =~ "Baseline \"home\" saved"
  end

  test "run/1 --compare reports match and mismatch" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      compare_baseline: fn _device, "home" -> {:ok, :match} end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--compare", "home", "--node", "emu-1"]) end)

    assert output =~ "matches baseline"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      compare_baseline: fn _device, "home" -> {:error, :no_baseline} end
    })

    output =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--compare", "home", "--node", "emu-1"]) end)

    assert output =~ "No baseline named"
  end

  test "run/1 --record records video" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      record: fn _device, opts ->
        assert opts[:duration] == 5
        {:ok, "/tmp/r.mp4"}
      end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Screen.run(["--record", "--duration", "5", "--node", "emu-1"])
      end)

    assert output =~ "Recording saved to: /tmp/r.mp4"
  end

  test "run/1 --list no devices and ios devices" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      list_android: fn -> [] end,
      list_ios: fn -> [] end
    })

    output = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--list"]) end)
    assert output =~ "No devices found"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      list_android: fn -> [] end,
      list_ios: fn -> [%{name: "iPhone", serial: "U1"}] end
    })

    output2 = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--list"]) end)
    assert output2 =~ "iOS: iPhone (U1)"
  end

  test "run/1 --preview success, error, and raised exception" do
    parent = self()

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      live_preview: fn _dev, _opts ->
        send(parent, :preview_started)
        {:ok, self()}
      end,
      sleep: fn -> send(parent, :slept) end
    })

    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Screen.run(["--preview", "--node", "emu-1", "--port", "6000"])
      end)

    assert output =~ "Press Ctrl+C"
    assert_received :preview_started
    assert_received :slept

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      live_preview: fn _dev, _opts -> {:error, :no_device} end
    })

    output2 = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--preview", "--node", "emu-1"]) end)
    assert output2 =~ "Failed to start preview"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      live_preview: fn _dev, _opts -> raise "preview boom" end
    })

    output3 = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--preview", "--node", "emu-1"]) end)
    assert output3 =~ "Error: preview boom"
  end

  test "capture binary data saved or reported", %{} do
    tmp = Path.join(System.tmp_dir!(), "dala_screen_#{System.unique_integer([:positive])}.png")
    on_exit(fn -> File.rm(tmp) end)

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      capture: fn _dev, _opts -> {:ok, "PNGDATA"} end
    })

    out = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--capture", "--node", "emu-1"]) end)
    assert out =~ "Screenshot captured (7 bytes)"
    assert out =~ "Use --save-as to save to file"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      capture: fn _dev, opts -> {:ok, Keyword.get(opts, :save_as, "PNGDATA")} end
    })

    out2 =
      capture_io(fn ->
        Mix.Tasks.Dala.Screen.run(["--capture", "--node", "emu-1", "--save-as", tmp])
      end)

    assert out2 =~ "Screenshot saved to: #{tmp}"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      capture: fn _dev, _opts -> {:error, :adb_error} end
    })

    out3 = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--capture", "--node", "emu-1"]) end)
    assert out3 =~ "Failed to capture"
  end

  test "compare changed and errors, save baseline error, record error" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      compare_baseline: fn _dev, "home" ->
        {:ok, {:changed, %{baseline: "a.png", current: "b.png", size_a: 10, size_b: 20}}}
      end
    })

    out =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--compare", "home", "--node", "emu-1"]) end)

    assert out =~ "differs from baseline"
    assert out =~ "baseline: a.png"
    assert out =~ "current:  b.png"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      compare_baseline: fn _dev, "home" -> {:error, :weird} end
    })

    out2 =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--compare", "home", "--node", "emu-1"]) end)

    assert out2 =~ "Failed to compare"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      save_baseline: fn _dev, "home" -> {:error, :disk_full} end
    })

    out3 =
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--baseline", "home", "--node", "emu-1"]) end)

    assert out3 =~ "Failed to save baseline"

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      record: fn _dev, _opts -> {:error, :no_rec} end
    })

    out4 = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--record", "--node", "emu-1"]) end)
    assert out4 =~ "Failed to record"
  end

  test "auto-detects device, raises when none, and defaults to usage" do
    Application.put_env(:dala_dev, :screen_task_hooks, %{
      list_android: fn -> [] end,
      list_ios: fn -> [] end
    })

    assert_raise Mix.Error, ~r/No devices found/, fn ->
      capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--capture"]) end)
    end

    Application.put_env(:dala_dev, :screen_task_hooks, %{
      list_android: fn -> [%{name: "Pixel", serial: "emu-1"}] end,
      list_ios: fn -> [] end,
      capture: fn _dev, _opts -> {:ok, "OK"} end
    })

    out = capture_io(fn -> Mix.Tasks.Dala.Screen.run(["--capture"]) end)
    assert out =~ "Using device: Pixel"

    out2 = capture_io(fn -> Mix.Tasks.Dala.Screen.run([]) end)
    assert out2 =~ "Usage:"
  end
end
