defmodule DalaDev.Server.LogStreamerGenserverTest do
  use ExUnit.Case, async: false

  alias DalaDev.Server.LogStreamer

  setup do
    case start_supervised({Phoenix.PubSub, name: DalaDev.PubSub}) do
      {:ok, _} -> :ok
      {:error, {:already_started, _}} -> :ok
      other -> other
    end

    start_supervised!(DalaDev.Server.LogBuffer)

    prev = Application.get_env(:dala_dev, :device_poller_android_lister)
    prev_ios = Application.get_env(:dala_dev, :device_poller_ios_lister)

    Application.put_env(:dala_dev, :device_poller_android_lister, fn -> [] end)
    Application.put_env(:dala_dev, :device_poller_ios_lister, fn -> [] end)

    start_supervised!({DalaDev.Server.DevicePoller, []})

    on_exit(fn ->
      Process.delete(:dala_log_streamer_open_port)
      Process.delete(:dala_log_streamer_close_port)
      Process.delete(:dala_log_streamer_find_exe)

      if prev,
        do: Application.put_env(:dala_dev, :device_poller_android_lister, prev),
        else: Application.delete_env(:dala_dev, :device_poller_android_lister)

      if prev_ios,
        do: Application.put_env(:dala_dev, :device_poller_ios_lister, prev_ios),
        else: Application.delete_env(:dala_dev, :device_poller_ios_lister)
    end)

    :ok
  end

  test "init, subscribe callback, and direct handle_info branches" do
    assert {:ok, state} = LogStreamer.init([])
    assert state.ports == %{}

    # unknown message
    assert {:noreply, ^state} = LogStreamer.handle_info(:unknown, state)

    # port not tracked by state -> broadcast_line finds no serial
    fake_port = self()

    assert {:noreply, ^state} =
             LogStreamer.handle_info({fake_port, {:data, {:eol, "I/Tag(1): hi"}}}, state)

    assert {:noreply, ^state} =
             LogStreamer.handle_info({fake_port, {:data, {:noeol, "partial"}}}, state)

    # port tracked -> parses and pushes to LogBuffer
    tracked = %LogStreamer{ports: %{"S1" => fake_port}}

    assert {:noreply, ^tracked} =
             LogStreamer.handle_info(
               {fake_port, {:data, {:eol, "I/DalaBeam(1): hello"}}},
               tracked
             )

    assert Enum.any?(DalaDev.Server.LogBuffer.get(), &(&1.message == "hello"))

    # exit_status removes port and schedules reopen
    assert {:noreply, %LogStreamer{ports: %{}}} =
             LogStreamer.handle_info({fake_port, {:exit_status, 1}}, tracked)

    # unknown port exit_status = no serial
    assert {:noreply, ^tracked} =
             LogStreamer.handle_info({:untracked_port, {:exit_status, 1}}, tracked)

    Process.delete(:reopen_msg)
    # drain the reopen timer is 2s later; avoid waiting. Assert timer is not in mailbox yet
  end

  test "devices_updated adds and removes ports" do
    parent = self()
    Process.put(:dala_log_streamer_find_exe, fn _ -> "/usr/bin/fake" end)
    Process.put(:dala_log_streamer_open_port, fn _exe, args -> {:port, Enum.join(args, " ")} end)
    Process.put(:dala_log_streamer_close_port, fn port -> send(parent, {:closed, port}) end)

    state = %LogStreamer{ports: %{"OLD" => :old_port}}

    # removes OLD, adds android + ios + unknown platform
    devices = [
      %{platform: :android, serial: "A1"},
      %{platform: :ios, serial: "I1"},
      %{platform: :other, serial: "X1"}
    ]

    assert {:noreply, %LogStreamer{ports: ports}} =
             LogStreamer.handle_info({:devices_updated, devices}, state)

    assert Map.has_key?(ports, "A1")
    assert Map.has_key?(ports, "I1")
    refute Map.has_key?(ports, "X1")
    refute Map.has_key?(ports, "OLD")
    assert_received {:closed, :old_port}
  end

  test "reopen message branches" do
    Process.put(:dala_log_streamer_find_exe, fn _ -> "/usr/bin/fake" end)
    Process.put(:dala_log_streamer_open_port, fn _exe, _args -> :new_port end)

    state = %LogStreamer{ports: %{"S1" => :existing_port}}
    assert {:noreply, ^state} = LogStreamer.handle_info({:reopen, "S1"}, state)

    # Device not found after reopen -> no change
    empty = %LogStreamer{ports: %{}}
    assert {:noreply, ^empty} = LogStreamer.handle_info({:reopen, "NOPE"}, empty)
  end

  test "reopen reopens device when still connected" do
    parent = self()

    :sys.replace_state(DalaDev.Server.DevicePoller, fn st ->
      %{
        st
        | devices: [
            %DalaDev.Device{serial: "S9", platform: :android, name: "Phone", status: :connected}
          ]
      }
    end)

    Process.put(:dala_log_streamer_find_exe, fn _ -> "/usr/bin/fake" end)

    Process.put(:dala_log_streamer_open_port, fn _exe, _args ->
      send(parent, :opened)
      :new_port
    end)

    state = %LogStreamer{ports: %{}}

    assert {:noreply, %LogStreamer{ports: ports}} =
             LogStreamer.handle_info({:reopen, "S9"}, state)

    assert Map.has_key?(ports, "S9")
    assert_received :opened
  end
end
