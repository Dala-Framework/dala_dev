defmodule DalaDev.Deploy.Dist do
  @moduledoc false

  alias DalaDev.Device
  alias DalaDev.HotPush

  @cookie :dala_secret

  @spec connect_dist([DalaDev.Device.t()]) :: [atom()]
  def connect_dist(devices) do
    ensure_local_dist()

    Enum.flat_map(devices, fn device ->
      node = Device.node_name(device)
      Node.set_cookie(node, @cookie)
      if Node.connect(node), do: [node], else: []
    end)
  rescue
    _ -> []
  end

  @spec ensure_local_dist() :: :ok | {:ok, pid()}
  def ensure_local_dist do
    unless Node.alive?() do
      Node.start(:"dala_dev@127.0.0.1", :longnames)
      Node.set_cookie(@cookie)
    end
  end

  @spec push_via_dist(atom(), DalaDev.Device.t()) :: {:ok, DalaDev.Device.t()} | {:error, String.t()}
  def push_via_dist(node, device) do
    {_pushed, failed} = HotPush.push_all([node])

    if failed == [] do
      :rpc.call(node, :erlang, :send, [:dala_screen, :__dala_hot_reload__])
      {:ok, device}
    else
      mods = Enum.map_join(failed, ", ", fn {mod, _} -> inspect(mod) end)
      {:error, "dist push failed for: #{mods}"}
    end
  end
end
