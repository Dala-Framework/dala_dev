defmodule DalaDev.TunnelSeamTest do
  use ExUnit.Case, async: false

  alias DalaDev.Tunnel
  alias DalaDev.Device

  setup do
    on_exit(fn ->
      Process.delete(:dala_tunnel_adb)
      Process.delete(:dala_tunnel_sys_cmd)
    end)

    :ok
  end

  test "dist_port offsets by index" do
    assert Tunnel.dist_port(0) == 9100
    assert Tunnel.dist_port(2) == 9102
  end

  test "setup android assigns dist port and runs reverse/forward" do
    parent = self()

    Process.put(:dala_tunnel_adb, fn args, _opts ->
      send(parent, {:adb, args})
      {:ok, ""}
    end)

    device = %Device{platform: :android, serial: "S1", status: :discovered}
    assert {:ok, d} = Tunnel.setup(device, 1)
    assert d.dist_port == 9101
    assert d.status == :tunneled

    assert_receive {:adb, ["-s", "S1", "reverse", "tcp:4369", "tcp:4369"]}
    assert_receive {:adb, ["-s", "S1", "forward", "tcp:9101", "tcp:9100"]}
  end

  test "setup android returns error when reverse fails" do
    Process.put(:dala_tunnel_adb, fn _args, _opts -> {:error, "boom"} end)
    device = %Device{platform: :android, serial: "S1", status: :discovered}
    assert {:error, msg} = Tunnel.setup(device, 1)
    assert msg =~ "reverse"
  end

  test "setup android returns error when forward fails" do
    Process.put(:dala_tunnel_adb, fn
      args, _opts ->
        if Enum.member?(args, "forward"), do: {:error, "fwd"}, else: {:ok, ""}
    end)

    device = %Device{platform: :android, serial: "S1", status: :discovered}
    assert {:error, msg} = Tunnel.setup(device, 1)
    assert msg =~ "forward"
  end

  test "setup ios physical with known host_ip is a no-op tunnel" do
    device = %Device{
      platform: :ios,
      type: :physical,
      serial: "UDID",
      host_ip: "169.254.1.2",
      status: :discovered
    }

    assert {:ok, d} = Tunnel.setup(device, 0)
    assert d.status == :tunneled
  end

  test "setup ios physical resolves USB IP from ARP" do
    Process.put(:dala_tunnel_sys_cmd, fn "arp", ["-a"], _opts ->
      {"kevins-iphone.local (169.254.12.34) at aa:bb:cc:dd:ee:ff on en11\n", 0}
    end)

    device = %Device{platform: :ios, type: :physical, serial: "UDID", status: :discovered}
    assert {:ok, d} = Tunnel.setup(device, 0)
    assert d.host_ip == "169.254.12.34"
    assert d.dist_port == 9100
    assert d.status == :tunneled
  end

  test "setup ios physical pings incomplete ARP entries then resolves" do
    parent = self()

    Process.put(:dala_tunnel_sys_cmd, fn
      "arp", ["-a"], _opts ->
        send(parent, :arp)
        # first call returns incomplete; after ping return resolved — via Agent-like counter
        n = Process.get(:arp_calls, 0)
        Process.put(:arp_calls, n + 1)

        if n < 2 do
          {"iphone.local (169.254.99.1) at (incomplete) on en11\n", 0}
        else
          {"iphone.local (169.254.99.1) at aa:bb:cc:dd:ee:ff on en11\n", 0}
        end

      "ping", ["-c", "1", "-t", "2", "169.254.99.1"], _opts ->
        send(parent, :ping)
        {"", 0}
    end)

    device = %Device{platform: :ios, type: :physical, serial: "UDID", status: :discovered}
    assert {:ok, d} = Tunnel.setup(device, 0)
    assert d.host_ip == "169.254.99.1"
    assert_received :ping
    Process.delete(:arp_calls)
  end

  test "setup ios physical errors when no USB IP in ARP" do
    Process.put(:dala_tunnel_sys_cmd, fn "arp", ["-a"], _opts -> {"nothing\n", 0} end)
    device = %Device{platform: :ios, type: :physical, serial: "UDID", status: :discovered}
    assert {:error, msg} = Tunnel.setup(device, 0)
    assert msg =~ "device usb ip"
  end

  test "setup ios simulator only assigns dist port" do
    device = %Device{platform: :ios, type: :simulator, serial: "UDID", status: :discovered}
    assert {:ok, d} = Tunnel.setup(device, 1)
    assert d.dist_port == 9101
    assert d.status == :tunneled
  end

  test "teardown android removes reverse and forward" do
    parent = self()

    Process.put(:dala_tunnel_adb, fn args, _opts ->
      send(parent, {:adb, args})
      {:ok, ""}
    end)

    device = %Device{platform: :android, type: :device, serial: "S1", dist_port: 9100}
    assert :ok = Tunnel.teardown(device)
    assert_receive {:adb, ["-s", "S1", "reverse", "--remove", "tcp:4369"]}
    assert_receive {:adb, ["-s", "S1", "forward", "--remove", "tcp:9100"]}
  end

  test "teardown ios physical kills iproxy and ios simulator is no-op" do
    parent = self()

    Process.put(:dala_tunnel_sys_cmd, fn "sh", args, _opts ->
      send(parent, {:sh, args})
      {"", 0}
    end)

    phys = %Device{platform: :ios, type: :physical, serial: "UDID", dist_port: 9100}
    assert :ok = Tunnel.teardown(phys)
    assert_receive {:sh, [_, cmd]}
    assert cmd =~ "lsof -ti tcp:9100"

    sim = %Device{platform: :ios, type: :simulator, serial: "UDID", dist_port: 9100}
    assert :ok = Tunnel.teardown(sim)
  end
end
