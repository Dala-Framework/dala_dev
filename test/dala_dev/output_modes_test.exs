defmodule DalaDev.OutputModesTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.{CLI, Diagnostic, Diagnostics, Output}

  setup do
    Output.configure(quiet: false, json: false, verbose: false)

    on_exit(fn ->
      Output.configure(quiet: false, json: false, verbose: false)
      System.delete_env("DALA_OUTPUT_MODE_TEST")
    end)

    :ok
  end

  test "CLI.configure_output wires quiet, json, and verbose" do
    assert :ok = CLI.configure_output(quiet: true, json: true, verbose: true)
    assert Output.quiet?()
    assert Output.json?()
    assert Output.verbose?()

    assert :ok = CLI.configure_output([])
    refute Output.quiet?()
    refute Output.json?()
    refute Output.verbose?()
  end

  test "human mode prints all message levels to stdout" do
    output =
      capture_io(:stdio, fn ->
        Output.step("Deploying", "targets")
        Output.info("info line")
        Output.success("success line")
        Output.warn("warn line")
        Output.error("error line")
        Output.hint("hint line")
      end)

    assert output =~ "Deploying targets"
    assert output =~ "info line"
    assert output =~ "success line"
    assert output =~ "warn line"
    assert output =~ "error line"
    assert output =~ "hint line"
  end

  test "quiet mode keeps only errors and remediation hints" do
    Output.configure(quiet: true)

    output =
      capture_io(:stdio, fn ->
        Output.step("Deploying")
        Output.info("hidden info")
        Output.success("hidden success")
        Output.warn("hidden warn")
        Output.error("visible error")
        Output.hint("visible hint")
      end)

    refute output =~ "hidden info"
    refute output =~ "hidden success"
    refute output =~ "hidden warn"
    refute output =~ "Deploying"
    assert output =~ "visible error"
    assert output =~ "visible hint"
  end

  test "verbose messages appear only when verbose is enabled" do
    hidden = capture_io(:stdio, fn -> Output.verbose("command evidence") end)
    refute hidden =~ "command evidence"

    Output.configure(verbose: true)
    visible = capture_io(:stdio, fn -> Output.verbose("command evidence") end)
    assert visible =~ "command evidence"
  end

  test "JSON mode keeps human progress off stdout and emits one parseable document" do
    Output.configure(json: true)

    {stdout, stderr} =
      capture_both(fn ->
        Output.step("Building")
        Output.info("progress")
        Output.warn("a warning")
        Output.error("an error")
        Output.json(%{ok: false, diagnostics: [Diagnostic.to_map(Diagnostic.error("x", "bad"))]})
      end)

    assert {:ok, decoded} = Jason.decode(String.trim(stdout))
    assert decoded["ok"] == false
    assert [%{"id" => "x", "severity" => "error"}] = decoded["diagnostics"]
    assert stderr =~ "Building"
    assert stderr =~ "progress"
    assert stderr =~ "a warning"
    refute stdout =~ "Building"
  end

  test "warning-only diagnostics exit zero" do
    diagnostics = [Diagnostic.warn("doctor.tools.epmd", "epmd not running")]
    assert :ok = Diagnostics.fail_if_errors!(diagnostics)
  end

  test "error diagnostics exit non-zero via Mix.Error" do
    diagnostics = [
      Diagnostic.ok("a", "ok"),
      Diagnostic.error("build.android.gradle", "Gradle failed")
    ]

    assert_raise Mix.Error, ~r/1 check\(s\) failed/, fn ->
      Diagnostics.fail_if_errors!(diagnostics)
    end
  end

  test "failed JSON runs still emit a valid document before raising" do
    Output.configure(json: true)
    diagnostics = [Diagnostic.error("connect.preflight", "adb missing")]

    {stdout, _stderr} =
      capture_both(fn ->
        Output.json(%{ok: false, diagnostics: Diagnostics.to_map(diagnostics)})

        assert_raise Mix.Error, ~r/check\(s\) failed/, fn ->
          Diagnostics.fail_if_errors!(diagnostics)
        end
      end)

    assert {:ok, %{"ok" => false, "diagnostics" => [%{"id" => "connect.preflight"}]}} =
             Jason.decode(String.trim(stdout))
  end

  # Captures stdout and stderr separately.
  defp capture_both(fun) do
    parent = self()

    stdout =
      capture_io(:stdio, fn ->
        stderr =
          capture_io(:stderr, fn ->
            fun.()
          end)

        send(parent, {:stderr, stderr})
      end)

    assert_received {:stderr, stderr}
    {stdout, stderr}
  end
end
