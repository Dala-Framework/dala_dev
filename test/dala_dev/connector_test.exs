defmodule DalaDev.ConnectorTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  alias DalaDev.Connector

  # ── start_epmd/0 ─────────────────────────────────────────────────────────────

  describe "start_epmd/0" do
    test "returns without raising" do
      # epmd is present on any OTP install; just verify it doesn't crash.
      # Returns {output, exit_code} when epmd is found, :ok when not in PATH.
      result = Connector.start_epmd()
      assert result == :ok or match?({_, _}, result)
    end

    test "is safe to call multiple times" do
      # epmd -daemon is idempotent — subsequent calls exit 0 immediately.
      r1 = Connector.start_epmd()
      r2 = Connector.start_epmd()
      assert r1 == :ok or match?({_, _}, r1)
      assert r2 == :ok or match?({_, _}, r2)
    end
  end

  # ── handle_dist_start/2 ───────────────────────────────────────────────────────

  describe "handle_dist_start/2" do
    test "raises Mix.Error with epmd hint on generic failure" do
      assert_raise Mix.Error, ~r/epmd -daemon/, fn ->
        Connector.handle_dist_start({:error, :econnrefused}, :dala_secret)
      end
    end

    test "error message includes the failure reason" do
      assert_raise Mix.Error, ~r/econnrefused/, fn ->
        Connector.handle_dist_start({:error, :econnrefused}, :dala_secret)
      end
    end

    test "error message points to mix dala.doctor" do
      assert_raise Mix.Error, ~r/mix dala\.doctor/, fn ->
        Connector.handle_dist_start({:error, :something_else}, :dala_secret)
      end
    end

    test "error message includes the retry instruction" do
      assert_raise Mix.Error, ~r/mix dala\.connect/, fn ->
        Connector.handle_dist_start({:error, :enoent}, :dala_secret)
      end
    end

    @tag :integration
    test "sets cookie when Node.start succeeds" do
      # Requires distribution — only run with --only integration.
      # Ensures the success path doesn't raise.
      case Node.start(
             :"connector_test_#{System.unique_integer([:positive])}@127.0.0.1",
             :longnames
           ) do
        {:ok, _} ->
          Connector.handle_dist_start({:ok, self()}, :test_cookie)
          assert Node.get_cookie() == :test_cookie

        {:error, {:already_started, _}} ->
          Connector.handle_dist_start({:error, {:already_started, self()}}, Node.get_cookie())

        {:error, _reason} ->
          # EPMD not available in this CI environment — skip rather than fail.
          :ok
      end
    end

    @tag :integration
    test "sets cookie on already_started" do
      # already_started means distribution is running — cookie update should succeed.
      case Node.start(
             :"connector_test2_#{System.unique_integer([:positive])}@127.0.0.1",
             :longnames
           ) do
        result when result in [{:ok, self()}, {:error, {:already_started, self()}}] ->
          Connector.handle_dist_start(
            {:error, {:already_started, self()}},
            :already_started_cookie
          )

          assert Node.get_cookie() == :already_started_cookie

        {:error, _} ->
          :ok
      end
    end
  end

  describe "connect_all/1" do
    test "returns empty when no devices discovered" do
      assert {[], []} = Connector.connect_all(discover: fn -> [] end)
    end

    test "connects discovered devices with injected hooks" do
      device = %DalaDev.Device{
        serial: "S1",
        name: "Phone",
        platform: :android,
        type: :device,
        status: :connected
      }

      tunneled = %{device | dist_port: 9100, node: :"app@127.0.0.1"}

      {connected, failed} =
        Connector.connect_all(
          discover: fn -> [device] end,
          setup_tunnels: fn [_] -> {[tunneled], []} end,
          kill_stale_fn: fn _ -> :ok end,
          restart_app: fn _ -> :ok end,
          ensure_dist: fn _cookie -> :ok end,
          enable_accessibility: fn _ -> :ok end,
          wait_for_nodes: fn [_], _cookie -> {[tunneled], []} end
        )

      assert [^tunneled] = connected
      assert failed == []
    end

    test "reports failed tunnels and nodes" do
      device = %DalaDev.Device{
        serial: "S2",
        name: "Bad",
        platform: :ios,
        type: :simulator,
        status: :connected
      }

      failed_t = %{device | status: :error, error: "nope"}

      {connected, failed} =
        Connector.connect_all(
          discover: fn -> [device] end,
          setup_tunnels: fn [_] -> {[], [failed_t]} end,
          kill_stale_fn: fn _ -> :ok end,
          restart_app: fn _ -> :ok end,
          ensure_dist: fn _cookie -> :ok end,
          enable_accessibility: fn _ -> :ok end,
          wait_for_nodes: fn [], _cookie -> {[], []} end
        )

      assert connected == []
      assert [%{serial: "S2"}] = failed
    end
  end

  describe "connect_all/1 default internal hooks" do
    setup do
      on_exit(fn ->
        Process.delete(:dala_connector_sys_cmd)
        Process.delete(:dala_tunnel_adb)
        Process.delete(:dala_android_discovery_adb)
      end)

      :ok
    end

    test "uses default setup_tunnels/restart/kill_stale for android device" do
      device = %DalaDev.Device{
        platform: :android,
        type: :device,
        serial: "S1",
        name: "Pixel",
        status: :discovered
      }

      Application.put_env(:dala_dev, :watch_task_hooks, %{})

      Process.put(:dala_tunnel_adb, fn _args, _opts -> {:ok, ""} end)
      Process.put(:dala_android_discovery_adb, fn _args, _opts -> {:ok, ""} end)

      Process.put(:dala_connector_sys_cmd, fn
        "pgrep", _args, _opts -> {"", 1}
      end)

      tunneled = %{device | dist_port: 9100, status: :tunneled, node: :"app_android_x@127.0.0.1"}

      {connected, failed} =
        Connector.connect_all(
          discover: fn -> [device] end,
          ensure_dist: fn _cookie -> :ok end,
          wait_for_nodes: fn [_], _cookie -> {[tunneled], []} end
        )

      assert [%{serial: "S1", dist_port: 9100}] = connected
      assert failed == []
    end
  end

  test "connect_all kills stale simulator apps and reports unauthorized as skipped" do
    parent = self()

    android_unauth = %DalaDev.Device{
      platform: :android,
      type: :device,
      serial: "BAD1",
      name: nil,
      status: :unauthorized,
      error: "USB debugging not authorized"
    }

    sim = %DalaDev.Device{
      platform: :ios,
      type: :simulator,
      serial: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB",
      name: "iPhone Sim",
      status: :discovered
    }

    tunneled = %{sim | dist_port: 9101, status: :tunneled, node: :"app_ios_sim@127.0.0.1"}

    Process.put(:dala_connector_sys_cmd, fn
      "pgrep", _args, _opts ->
        {"123 /Library/Devices/AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA/data/App\n456 /Library/Devices/BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB/data/App\n",
         0}

      "kill", args, _opts ->
        send(parent, {:killed, args})
        {"", 0}
    end)

    output =
      capture_io(fn ->
        {connected, failed} =
          Connector.connect_all(
            discover: fn -> [android_unauth, sim] end,
            setup_tunnels: fn [_sim] -> {[tunneled], []} end,
            restart_app: fn _ -> :ok end,
            ensure_dist: fn _ -> :ok end,
            enable_accessibility: fn _ -> :ok end,
            wait_for_nodes: fn [_], _ ->
              {[], [%{tunneled | status: :error, error: "timed out waiting"}]}
            end
          )

        send(parent, {:result, connected, failed})
      end)

    assert_received {:killed, ["-9", "123"]}
    refute_received {:killed, ["-9", "456"]}
    assert_received {:result, [], failed}
    assert Enum.any?(failed, &(&1.serial == "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"))
    refute Enum.any?(failed, &(&1.serial == "BAD1"))
    assert output =~ "unauthorized"
  end
end
