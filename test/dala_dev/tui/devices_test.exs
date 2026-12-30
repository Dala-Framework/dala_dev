defmodule DalaDev.Tui.DevicesTest do
  use ExUnit.Case, async: true

  alias DalaDev.Tui.Devices

  test "from_device maps DalaDev.Device to tui device" do
    device = %DalaDev.Device{
      serial: "ABC",
      platform: :android,
      type: :device,
      name: "Pixel",
      status: :connected,
      node: :n@host,
      dist_port: 9100,
      host_ip: "127.0.0.1"
    }

    tui = Devices.from_device(device)
    assert tui.id == "ABC"
    assert tui.platform == :android
    assert tui.status == :connected
    assert tui.node == :n@host
  end

  test "display_name includes type" do
    assert Devices.display_name(%Devices{name: "Pixel", type: :device}) == "Pixel (device)"

    assert Devices.display_name(%Devices{name: "iPhone", type: :simulator}) ==
             "iPhone (simulator)"
  end

  test "status_icon and summary" do
    d = %Devices{
      name: "Pixel",
      type: :device,
      status: :connected,
      node: :n@h,
      dist_port: 9100,
      host_ip: "1.2.3.4",
      version: "1.0"
    }

    assert Devices.status_icon(d) == "🟢"
    assert Devices.status_icon(%Devices{status: :error}) == "❌"
    s = Devices.summary(d)
    assert s =~ "Pixel"
    assert s =~ "connected"
  end

  test "node_name derives from node or platform/serial/name" do
    assert Devices.node_name(%Devices{node: :n@h}) == :n@h
    assert Devices.node_name(%Devices{platform: :android, serial: "ABC"}) == :dala_app_android_abc

    assert Devices.node_name(%Devices{platform: :ios, serial: nil, name: "My Phone"}) ==
             :dala_app_ios_my_phone
  end

  test "display_name covers all types" do
    assert Devices.display_name(%Devices{name: "A", type: :emulator}) == "A (emulator)"
    assert Devices.display_name(%Devices{name: "A", type: :physical}) == "A (physical)"
    assert Devices.display_name(%Devices{name: "A", type: :device}) == "A (device)"
  end

  test "icons and labels cover all statuses" do
    assert Devices.status_icon(%Devices{status: :tunneled}) == "🟡"
    assert Devices.status_icon(%Devices{status: :discovered}) == "⚪"
    assert Devices.status_icon(%Devices{status: :unauthorized}) == "🔴"
    assert Devices.status_icon(%Devices{status: :bogus}) == "❓"

    assert Devices.platform_icon(%Devices{platform: :android}) == "🤖"
    assert Devices.platform_icon(%Devices{platform: :ios}) == "🍎"
    assert Devices.platform_icon(%Devices{platform: :unknown}) == "📱"

    assert Devices.status_label(%Devices{status: :tunneled}) == "tunneled"
    assert Devices.status_label(%Devices{status: :discovered}) == "discovered"
    assert Devices.status_label(%Devices{status: :unauthorized}) == "unauthorized"
    assert Devices.status_label(%Devices{status: :error}) == "error"
    assert Devices.status_label(%Devices{status: :weird}) == "weird"
  end

  test "summary includes port or ip when no node" do
    assert Devices.summary(%Devices{
             name: "A",
             type: :device,
             status: :connected,
             dist_port: 9100
           }) =~ "port: 9100"

    assert Devices.summary(%Devices{
             name: "A",
             type: :device,
             status: :connected,
             host_ip: "1.2.3.4"
           }) =~ "ip: 1.2.3.4"

    assert Devices.summary(%Devices{name: "A", type: :device, status: :connected}) ==
             "📱 A (device) — connected"
  end

  test "from_device normalizes statuses" do
    base = %DalaDev.Device{platform: :android, serial: "S"}

    assert Devices.from_device(%{base | status: :disconnected}).status == :discovered
    assert Devices.from_device(%{base | status: :offline}).status == :discovered
    assert Devices.from_device(%{base | status: :ok}).status == :connected
    assert Devices.from_device(%{base | status: nil}).status == :discovered
    assert Devices.from_device(%{base | status: :weird}).status == :weird
  end
end
