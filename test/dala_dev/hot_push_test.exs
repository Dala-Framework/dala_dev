defmodule DalaDev.HotPushTest do
  use ExUnit.Case, async: true

  alias DalaDev.HotPush

  # ── snapshot_beams/0 ─────────────────────────────────────────────────────────

  describe "snapshot_beams/0" do
    test "returns a non-empty map" do
      assert map_size(HotPush.snapshot_beams()) > 0
    end

    test "all keys are .beam paths" do
      HotPush.snapshot_beams()
      |> Map.keys()
      |> Enum.each(fn path -> assert String.ends_with?(path, ".beam") end)
    end

    test "all values are integer mtimes" do
      HotPush.snapshot_beams()
      |> Map.values()
      |> Enum.each(fn mtime -> assert is_integer(mtime) end)
    end
  end

  # ── push_changed/2 ───────────────────────────────────────────────────────────

  describe "push_changed/2" do
    test "returns {0, []} when nothing changed since snapshot" do
      snapshot = HotPush.snapshot_beams()
      # Snapshot taken, no compile ran — nothing should differ.
      assert {0, []} = HotPush.push_changed([], snapshot)
    end

    test "detects beam files not in snapshot (empty snapshot)" do
      # Empty snapshot means every runtime beam is "new".
      # push_changed only counts runtime deps — not dev-only deps like dala_dev itself.
      {pushed, failed} = HotPush.push_changed([], %{})
      assert failed == []
      assert pushed > 0
    end

    test "does not push files that haven't changed" do
      snapshot = HotPush.snapshot_beams()
      # Immediately re-check — mtimes are identical, so nothing should be pushed.
      {pushed, _} = HotPush.push_changed([], snapshot)
      assert pushed == 0
    end

    test "returns ok with no nodes (no RPC attempted)" do
      snapshot = HotPush.snapshot_beams()
      # Even with an empty node list, must not raise.
      assert {_pushed, _failed} = HotPush.push_changed([], snapshot)
    end
  end

  # ── push_all/1 ───────────────────────────────────────────────────────────────

  describe "push_all/1" do
    test "returns {count, []} with no nodes" do
      {pushed, failed} = HotPush.push_all([])
      assert is_integer(pushed)
      assert failed == []
    end

    test "push count is less than total beam files in _build" do
      # push_all only pushes runtime deps — dev-only deps (dala_dev itself, Bandit,
      # Phoenix, etc.) must be excluded even though their BEAMs are in _build/dev.
      total_beams = Path.wildcard("_build/dev/lib/*/ebin/*.beam") |> length()
      {pushed, _} = HotPush.push_all([])
      assert pushed > 0
      assert pushed < total_beams
    end
  end

  # ── push_changed_detailed/2 ─────────────────────────────────────────────────

  describe "push_changed_detailed/2" do
    test "returns {0, [], []} when nothing changed since snapshot" do
      snapshot = HotPush.snapshot_beams()
      assert {0, [], []} = HotPush.push_changed_detailed([], snapshot)
    end

    test "push_report/2 returns structured target and module outcome" do
      snapshot = HotPush.snapshot_beams()
      report = HotPush.push_report([], snapshot)

      assert report.targets == []
      assert report.pushed_count == 0
      assert report.modules == []
      assert report.failed == []
      assert report.ok? == true
      assert report.recovery == []
    end

    test "recovery_guidance/1 returns actionable retry guidance" do
      failed = [{MyApp.Foo, [{:"dala@127.0.0.1", "nodedown"}]}]
      [msg] = HotPush.recovery_guidance(failed)
      assert msg =~ "Reconnect"
      assert msg =~ "mix dala.push"
      assert msg =~ "mix dala.deploy"
    end

    test "reports changed module names when snapshot is empty" do
      {pushed, failed, modules} = HotPush.push_changed_detailed([], %{})

      assert failed == []
      assert pushed > 0
      assert pushed == length(modules)
      assert Enum.all?(modules, &is_atom/1)
      assert Enum.uniq(modules) == modules
    end

    test "module names correspond to runtime beam basenames" do
      {_pushed, _failed, modules} = HotPush.push_changed_detailed([], %{})

      # Should include known runtime modules from this project.
      assert DalaDev.HotPush in modules
      assert Enum.all?(modules, fn mod -> mod |> Atom.to_string() |> String.length() > 0 end)
    end

    test "unchanged snapshot produces no pushed modules" do
      snapshot = HotPush.snapshot_beams()
      {pushed, failed, modules} = HotPush.push_changed_detailed([], snapshot)

      assert pushed == 0
      assert failed == []
      assert modules == []
    end
  end
end
