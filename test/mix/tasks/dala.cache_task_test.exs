defmodule Mix.Tasks.Dala.CacheTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  test "run/1 lists caches read-only by default" do
    output = capture_io(fn -> Mix.Tasks.Dala.Cache.run(["--dry-run"]) end)
    assert output =~ "Dala OTP runtime cache"
  end

  test "run/1 with --clear --dry-run does not delete" do
    output = capture_io(fn -> Mix.Tasks.Dala.Cache.run(["--clear", "--dry-run"]) end)
    assert output =~ "nothing was deleted"
  end
end
