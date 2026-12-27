defmodule DalaDev.CmdTest do
  use ExUnit.Case, async: true

  alias DalaDev.Cmd

  describe "exec/3" do
    test "returns raw untrimmed output and exit code from the executor" do
      assert {:ok, {"  hello\n", 0}} =
               Cmd.exec("tool", ["arg"], exec: fn _cmd, _args, _opts -> {"  hello\n", 0} end)
    end

    test "passes cmd, args, and system options to the executor" do
      parent = self()

      assert {:ok, {"ok", 0}} =
               Cmd.exec(
                 "adb",
                 ["shell", "echo", "a b"],
                 stderr_to_stdout: false,
                 cd: "/tmp",
                 env: [{"FOO", "bar"}],
                 exec: fn cmd, args, opts ->
                   send(parent, {:invoked, cmd, args, opts})
                   {"ok", 0}
                 end
               )

      assert_received {:invoked, "adb", ["shell", "echo", "a b"], opts}
      assert opts[:stderr_to_stdout] == false
      assert opts[:cd] == "/tmp"
      assert opts[:env] == [{"FOO", "bar"}]
      refute Keyword.has_key?(opts, :exec)
      refute Keyword.has_key?(opts, :timeout)
    end

    test "returns non-zero exit codes as successful exec results" do
      assert {:ok, {"boom\n", 2}} =
               Cmd.exec("tool", [], exec: fn _cmd, _args, _opts -> {"boom\n", 2} end)
    end

    test "returns :timeout when the executor outlives the timeout" do
      start = System.monotonic_time(:millisecond)

      assert {:error, :timeout} =
               Cmd.exec("slow", [],
                 timeout: 50,
                 exec: fn _cmd, _args, _opts ->
                   Process.sleep(10_000)
                   {"late", 0}
                 end
               )

      elapsed = System.monotonic_time(:millisecond) - start
      assert elapsed < 5_000
    end

    test "wraps executor crashes as {:error, {:crashed, reason}}" do
      assert {:error, {:crashed, _reason}} =
               Cmd.exec("boom", [],
                 timeout: 1000,
                 exec: fn _cmd, _args, _opts -> raise "kaboom" end
               )

      assert {:error, {:crashed, _reason}} =
               Cmd.exec("boom", [], exec: fn _cmd, _args, _opts -> raise "kaboom" end)
    end

    test "rejects invalid executor results" do
      assert {:error, {:invalid_result, :nope}} =
               Cmd.exec("tool", [], exec: fn _cmd, _args, _opts -> :nope end)
    end

    test "runs a real command with the default executor" do
      assert {:ok, {"hi", 0}} = Cmd.exec("sh", ["-c", "printf hi"])
    end
  end

  describe "run/3" do
    test "returns trimmed output on success" do
      assert {:ok, "hello"} =
               Cmd.run("tool", ["x"], exec: fn _cmd, _args, _opts -> {"  hello \n", 0} end)
    end

    test "returns trimmed output on non-zero exit" do
      assert {:error, "boom"} =
               Cmd.run("tool", ["x"], exec: fn _cmd, _args, _opts -> {" boom\n", 1} end)
    end

    test "passes timeout errors through" do
      assert {:error, :timeout} =
               Cmd.run("slow", [],
                 timeout: 50,
                 exec: fn _cmd, _args, _opts ->
                   Process.sleep(10_000)
                   {"late", 0}
                 end
               )
    end

    test "passes crash errors through" do
      assert {:error, {:crashed, _reason}} =
               Cmd.run("boom", [], exec: fn _cmd, _args, _opts -> raise "kaboom" end)
    end

    test "runs a real command with the default executor" do
      assert {:ok, "hi"} = Cmd.run("sh", ["-c", "printf 'hi\\n'"])
      assert {:error, "boom"} = Cmd.run("sh", ["-c", "printf 'boom\\n'; exit 1"])
    end
  end
end
