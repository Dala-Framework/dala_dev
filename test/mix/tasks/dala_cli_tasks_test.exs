defmodule Mix.Tasks.Dala.BenchTaskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  describe "run/1" do
    @tag :slow
    test "runs standard benchmarks against the local node" do
      output =
        capture_io(fn ->
          Mix.Tasks.Dala.Bench.run(["--iterations", "1"])
        end)

      assert output =~ "Running standard benchmarks"
      assert output =~ "Iterations: 1"
    end
  end
end

defmodule Mix.Tasks.Dala.SyncUsageTest do
  use ExUnit.Case, async: false

  test "wrong argument count raises a usage error" do
    assert_raise Mix.Error, ~r/Usage: mix dala.sync/, fn ->
      Mix.Tasks.Dala.Sync.run(["only-one-arg"])
    end
  end
end

defmodule Mix.Tasks.Dala.PushFileUsageTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  test "wrong argument count raises a usage error" do
    assert_raise Mix.Error, ~r/Usage: mix dala.push_file/, fn ->
      Mix.Tasks.Dala.PushFile.run([])
    end
  end

  test "invalid on_conflict mode raises before touching any device" do
    assert_raise Mix.Error, ~r/Invalid on_conflict mode: bogus/, fn ->
      Mix.Tasks.Dala.PushFile.run(["a.txt", "/remote/a.txt", "--on_conflict", "bogus"])
    end
  end

  test "underscored --on_conflict flag is parsed (not silently dropped)" do
    # With no devices attached this is a no-op; the point is that the
    # documented underscore spelling reaches parse_conflict/1 instead of
    # being swallowed by OptionParser.
    output =
      capture_io(fn ->
        Mix.Tasks.Dala.PushFile.run(["a.txt", "/remote/a.txt", "--on_conflict", "skip"])
      end)

    refute output =~ "Usage:"
  end
end

defmodule Mix.Tasks.Dala.PullFileUsageTest do
  use ExUnit.Case, async: false

  test "wrong argument count raises a usage error" do
    assert_raise Mix.Error, ~r/Usage: mix dala.pull_file/, fn ->
      Mix.Tasks.Dala.PullFile.run([])
    end
  end
end

