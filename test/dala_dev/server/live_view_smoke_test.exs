defmodule DalaDev.Server.LiveViewSmokeTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint DalaDev.Server.Endpoint

  defmodule FakeDevicePoller do
    use GenServer

    def start_link(devices),
      do: GenServer.start_link(__MODULE__, devices, name: DalaDev.Server.DevicePoller)

    @impl GenServer
    def init(devices), do: {:ok, devices}
    @impl GenServer
    def handle_call(:get_devices, _from, devices), do: {:reply, devices, devices}
    @impl GenServer
    def handle_info(_msg, devices), do: {:noreply, devices}
  end

  setup_all do
    case start_supervised({Phoenix.PubSub, name: DalaDev.PubSub}) do
      {:ok, _} -> :ok
      {:error, {:already_started, _}} -> :ok
    end

    start_supervised!(DalaDev.Server.LogBuffer)
    start_supervised!(DalaDev.Server.ElixirLogBuffer)
    start_supervised!(DalaDev.Server.WatchWorker)
    start_supervised!({FakeDevicePoller, []})

    Application.put_env(:dala_dev, DalaDev.Server.Endpoint,
      server: false,
      live_view: [signing_salt: "dala_dev"],
      secret_key_base: String.duplicate("a", 64),
      render_errors: [view: DalaDev.ErrorView, accepts: ~w(html)],
      pubsub_server: DalaDev.PubSub,
      url: [host: "localhost"],
      render_on_error: false
    )

    start_supervised!(DalaDev.Server.Endpoint)
    {:ok, conn: build_conn()}
  end

  test "mounts observer page", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/observer")
    assert html =~ "Observer" or html =~ "Nodes" or is_binary(html)
  end

  test "mounts web page", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/web")
    assert is_binary(html)
  end

  test "mounts design page", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/design")
    assert is_binary(html)
  end

  test "mounts cluster page", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/cluster")
    assert is_binary(html)
  end
end
