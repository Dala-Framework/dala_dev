defmodule DalaDev.MixTaskHelpTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias DalaDev.MixTaskHelp
  alias DalaDev.Output

  setup do
    Output.configure(quiet: false, json: false)
    on_exit(fn -> Output.configure(quiet: false, json: false) end)
    :ok
  end

  describe "help_requested?/1" do
    test "detects -h" do
      assert MixTaskHelp.help_requested?(["-h"])
    end

    test "detects --help" do
      assert MixTaskHelp.help_requested?(["--help"])
    end

    test "detects help among other args" do
      assert MixTaskHelp.help_requested?(["--device", "abc", "-h"])
      assert MixTaskHelp.help_requested?(["--help", "--json"])
    end

    test "returns false for normal args" do
      refute MixTaskHelp.help_requested?([])
      refute MixTaskHelp.help_requested?(["--json", "--device", "x"])
      refute MixTaskHelp.help_requested?(nil)
    end
  end

  describe "render/1" do
    test "includes task name, shortdoc, and examples" do
      text = Mix.Tasks.Dala.Deploy |> MixTaskHelp.render() |> Enum.join("\n")

      assert text =~ "mix dala.deploy"
      assert text =~ "Build and deploy to all connected dala devices"
      assert text =~ "Examples:"
      assert text =~ "mix dala.deploy --native"
    end

    test "falls back to generated usage when no example lines exist" do
      text = Mix.Tasks.Dala.Observer |> MixTaskHelp.render() |> Enum.join("\n")

      assert text =~ "mix dala.observer"
      assert text =~ "Examples:"
      assert text =~ "mix dala.observer"
    end

    test "renders a task-specific guide for another task" do
      text = Mix.Tasks.Dala.Devices |> MixTaskHelp.render() |> Enum.join("\n")

      assert text =~ "mix dala.devices"
      assert text =~ "List all connected Android and iOS devices"
      refute text =~ "mix dala.deploy --native"
    end
  end

  describe "maybe_print_help/2" do
    test "prints help and returns true for -h" do
      output =
        capture_io(fn -> assert MixTaskHelp.maybe_print_help(["-h"], Mix.Tasks.Dala.Deploy) end)

      assert output =~ "mix dala.deploy"
      assert output =~ "Build and deploy to all connected dala devices"
      assert output =~ "mix dala.deploy --native"
    end

    test "prints help and returns true for --help" do
      output =
        capture_io(fn ->
          assert MixTaskHelp.maybe_print_help(["--help"], Mix.Tasks.Dala.Devices)
        end)

      assert output =~ "mix dala.devices"
      assert output =~ "List all connected Android and iOS devices"
    end

    test "returns false and prints nothing for normal args" do
      output =
        capture_io(fn ->
          refute MixTaskHelp.maybe_print_help(["--json"], Mix.Tasks.Dala.Deploy)
        end)

      assert output == ""
    end

    test "help takes precedence when mixed with other args" do
      output =
        capture_io(fn ->
          assert MixTaskHelp.maybe_print_help(["--device", "abc", "-h"], Mix.Tasks.Dala.Deploy)
        end)

      assert output =~ "mix dala.deploy"
      assert output =~ "Examples:"
    end
  end
end
