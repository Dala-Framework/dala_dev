defmodule Mix.Tasks.DalaMixTaskHelpTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.Output

  @task_files Path.wildcard("lib/mix/tasks/*.ex")

  setup do
    Output.configure(quiet: false, json: false)
    on_exit(fn -> Output.configure(quiet: false, json: false) end)
    :ok
  end

  test "covers all mix task files in the repo" do
    assert @task_files != []
    # Guard against accidentally missing a file in the enumeration.
    assert length(@task_files) >= 40
  end

  for file <- @task_files do
    mod =
      file
      |> File.read!()
      |> then(&Regex.run(~r/defmodule\s+(Mix\.Tasks\.[A-Za-z0-9_.]+)\s+do/, &1))
      |> case do
        [_, mod] -> Module.concat([mod])
        _ -> nil
      end

    task_name =
      case mod do
        nil -> nil
        mod -> Mix.Task.task_name(mod)
      end

    @file file
    @mod mod
    @task_name task_name

    test "help flag works for #{file}" do
      mod = @mod
      task_name = @task_name

      assert Code.ensure_loaded?(mod)

      for flag <- ["-h", "--help"] do
        output =
          capture_io(fn ->
            assert :ok == mod.run([flag])
          end)

        assert output =~ "mix #{task_name}"
        assert output =~ "Examples:"
      end
    end
  end

  test "help does not run normal task work for a no-arg side-effect task" do
    pid_file = Mix.Tasks.Dala.Watch.pid_file()
    existed? = File.exists?(pid_file)
    backup = if existed?, do: File.read!(pid_file), else: nil

    on_exit(fn ->
      if existed? do
        File.write!(pid_file, backup)
      else
        File.rm(pid_file)
      end
    end)

    File.rm(pid_file)

    output = capture_io(fn -> assert :ok == Mix.Tasks.Dala.WatchStop.run(["-h"]) end)

    assert output =~ "mix dala.watch_stop"
    refute output =~ "not running"
    refute File.exists?(pid_file)
  end

  test "help works for strict-parse task without parse error" do
    output = capture_io(fn -> assert :ok == Mix.Tasks.Dala.Bench.run(["--help"]) end)

    assert output =~ "mix dala.bench"
    assert output =~ "Examples:"
  end

  test "help works for manually parsed task with args present" do
    output =
      capture_io(fn ->
        assert :ok == Mix.Tasks.Dala.Gen.LiveScreen.run(["-h", "Dashboard"])
      end)

    assert output =~ "mix dala.gen.live_screen"
    refute output =~ "Usage: mix dala.gen.live_screen NAME"
  end
end
