defmodule DalaDev.Deploy.DistTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Dist

  describe "ensure_local_dist/0" do
    test "starts distribution when not alive and is safe to call again" do
      _ = Dist.ensure_local_dist()
      assert Node.alive?()
      assert Node.self() == :"dala_dev@127.0.0.1"

      # Idempotent no-op path
      assert Dist.ensure_local_dist() == nil
      assert Node.alive?()
    end
  end

  describe "connect_dist/1" do
    test "returns empty list when no devices are given" do
      assert Dist.connect_dist([]) == []
    end
  end
end
