defmodule Mix.Tasks.Dala.BenchDoorsTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    tmp = Path.join(System.tmp_dir!(), "dala_bench_task_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    %{tmp: tmp}
  end

  test "standard benchmark with report", %{tmp: tmp} do
    report = Path.join(tmp, "report.txt")

    out =
      capture_io(fn ->
        Mix.Tasks.Dala.Bench.run(["--iterations", "1", "--report", report, "--format", "text"])
      end)

    assert out =~ "Running standard benchmarks"
    assert out =~ "List mapping"
    assert out =~ "Report saved"
    assert File.exists?(report)
  end

  test "custom benchmark runs existing file and reports missing/raising files", %{tmp: tmp} do
    script = Path.join(tmp, "bench.exs")
    File.write!(script, "IO.puts(\"custom bench ran\")\n")

    out = capture_io(fn -> Mix.Tasks.Dala.Bench.run(["--test", script]) end)
    assert out =~ "Running custom benchmark"
    assert out =~ "custom bench ran"

    missing = Path.join(tmp, "missing.exs")
    out2 = capture_io(fn -> Mix.Tasks.Dala.Bench.run(["--test", missing]) end)
    assert out2 =~ "Benchmark file not found"

    bad = Path.join(tmp, "bad.exs")
    File.write!(bad, "raise \"boom\"\n")
    out3 = capture_io(fn -> Mix.Tasks.Dala.Bench.run(["--test", bad]) end)
    assert out3 =~ "Failed to run benchmark"
    assert out3 =~ "boom"
  end

  test "compare benchmarks local node and writes report", %{tmp: tmp} do
    report = Path.join(tmp, "cmp.txt")

    out =
      capture_io(fn ->
        Mix.Tasks.Dala.Bench.run([
          "--compare",
          to_string(Node.self()),
          "--iterations",
          "1",
          "--report",
          report
        ])
      end)

    assert out =~ "Comparing performance"
    assert out =~ "Node:"
    assert out =~ "Report saved"
    assert File.exists?(report)
  end
end
