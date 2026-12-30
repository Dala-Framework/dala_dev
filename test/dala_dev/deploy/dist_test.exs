defmodule DalaDev.Deploy.DistTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Dist

  setup do
    prev_push = Application.get_env(:dala_dev, :dist_push_all)
    prev_rpc = Application.get_env(:dala_dev, :dist_rpc)

    on_exit(fn ->
      if prev_push,
        do: Application.put_env(:dala_dev, :dist_push_all, prev_push),
        else: Application.delete_env(:dala_dev, :dist_push_all)

      if prev_rpc,
        do: Application.put_env(:dala_dev, :dist_rpc, prev_rpc),
        else: Application.delete_env(:dala_dev, :dist_rpc)
    end)

    :ok
  end

  test "push_via_dist/2 returns ok on success" do
    Application.put_env(:dala_dev, :dist_push_all, fn [_] -> {1, []} end)
    Application.put_env(:dala_dev, :dist_rpc, fn _n, :erlang, :send, _a -> :ok end)

    device = %DalaDev.Device{
      platform: :android,
      serial: "S1",
      type: :physical,
      status: :connected
    }

    assert {:ok, ^device} = Dist.push_via_dist(:n1@host, device)
  end

  test "push_via_dist/2 returns error on failures" do
    Application.put_env(:dala_dev, :dist_push_all, fn [_] -> {0, [{Foo, :bad}]} end)

    device = %DalaDev.Device{
      platform: :android,
      serial: "S1",
      type: :physical,
      status: :connected
    }

    assert {:error, msg} = Dist.push_via_dist(:n1@host, device)
    assert msg =~ "Foo"
  end
end
