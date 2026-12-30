defmodule Mix.Tasks.Dala.ShellTaskTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  alias Mix.Tasks.Dala.Shell

  test "handle_plan/4 handles unsupported" do
    output = capture_io(fn -> Shell.handle_plan(:unsupported, "iPhone", "com.app", false) end)
    assert output =~ "no CLI-accessible app sandbox"
  end

  test "handle_plan/4 prints dir command" do
    output = capture_io(fn -> Shell.handle_plan({:dir, "echo /tmp"}, "sim", "com.app", false) end)
    assert output =~ "app data container"
    assert output =~ "echo /tmp"
  end

  test "handle_plan/4 prints shell command" do
    output =
      capture_io(fn ->
        Shell.handle_plan({:shell, "adb shell run-as com.app"}, "android", "com.app", false)
      end)

    assert output =~ "app sandbox"
    assert output =~ "adb shell run-as com.app"
  end
end

defmodule Mix.Tasks.Dala.ShellTaskExecTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  alias Mix.Tasks.Dala.Shell

  test "handle_plan/4 executes command" do
    output = capture_io(fn -> Shell.handle_plan({:exec, "true"}, "android", "com.app", true) end)
    assert output =~ "Running in android"
  end
end
