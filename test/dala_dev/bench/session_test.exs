defmodule DalaDev.Bench.SessionTest do
  use ExUnit.Case, async: true

  alias DalaDev.Bench.{Probe, Reconnector, Session}

  test "maybe_reconnect/4 returns a reconnector on no_action" do
    reconnector = Reconnector.new(:demo@host, :cookie, [])
    probe = %Probe{}
    out = Session.maybe_reconnect(reconnector, probe, :demo@host, fn _ -> true end)
    assert %Reconnector{} = out
  end

  test "maybe_reconnect/4 returns a reconnector when no node" do
    reconnector = Reconnector.new(:demo@host, :cookie, [])
    probe = %Probe{}
    out = Session.maybe_reconnect(reconnector, probe, nil, fn _ -> false end)
    assert %Reconnector{} = out
  end
end
