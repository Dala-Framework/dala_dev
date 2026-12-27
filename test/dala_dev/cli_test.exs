defmodule DalaDev.CLITest do
  use ExUnit.Case, async: false

  alias DalaDev.CLI
  alias DalaDev.Output

  @switches [
    dry_run: :boolean,
    count: :integer,
    mode: :string,
    quiet: :boolean,
    json: :boolean
  ]

  setup do
    Output.configure(quiet: false, json: false)
    on_exit(fn -> Output.configure(quiet: false, json: false) end)
    :ok
  end

  describe "parse/2" do
    test "parses hyphenated and underscored long flags identically" do
      assert {opts, [], []} = CLI.parse(["--dry-run", "--mode", "fast"], switches: @switches)
      assert opts[:dry_run] == true
      assert opts[:mode] == "fast"

      assert {opts, [], []} = CLI.parse(["--dry_run", "--mode=fast"], switches: @switches)
      assert opts[:dry_run] == true
      assert opts[:mode] == "fast"
    end

    test "normalizes underscored flags with equals values" do
      assert {opts, [], []} = CLI.parse(["--count=3"], switches: @switches)
      assert opts[:count] == 3
    end

    test "supports aliases" do
      assert {opts, [], []} =
               CLI.parse(["-n", "5"], switches: [count: :integer], aliases: [n: :count])

      assert opts[:count] == 5
    end

    test "returns positional arguments and invalid options unchanged" do
      assert {opts, positional, invalid} =
               CLI.parse(["file.txt", "--dry_run", "--unknown"], strict: @switches)

      assert opts[:dry_run] == true
      assert positional == ["file.txt"]
      assert [{"--unknown", nil}] = invalid
    end

    test "accepts nil args as an empty list" do
      assert {opts, [], []} = CLI.parse(nil, switches: @switches)
      assert opts == []
    end

    test "supports strict mode switches" do
      assert {opts, ["x"], []} = CLI.parse(["--dry_run", "x"], strict: [dry_run: :boolean])
      assert opts[:dry_run] == true
    end
  end

  describe "parse!/2" do
    test "parses normalized args" do
      assert {opts, []} = CLI.parse!(["--dry_run"], switches: @switches)
      assert opts[:dry_run] == true
    end

    test "raises on invalid options" do
      assert_raise OptionParser.ParseError, fn ->
        CLI.parse!(["--bogus"], strict: @switches)
      end
    end
  end

  describe "configure_output/1" do
    test "configures quiet and json modes from parsed opts" do
      assert :ok = CLI.configure_output(quiet: true, json: true)
      assert Output.quiet?()
      assert Output.json?()
    end

    test "defaults modes to false when absent" do
      CLI.configure_output(quiet: true, json: true)
      assert :ok = CLI.configure_output([])
      refute Output.quiet?()
      refute Output.json?()
    end
  end
end
