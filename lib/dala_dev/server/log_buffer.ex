defmodule DalaDev.Server.LogBuffer do
  @moduledoc """
  Holds the last N log lines in memory so the LiveView can restore them on
  reconnect without losing context from before a crash or page refresh.
  """
  use GenServer

  @limit 500

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @spec get() :: [map()]
  def get, do: GenServer.call(__MODULE__, :get)

  @spec get(keyword()) :: [map()]
  def get(opts) when is_list(opts) do
    GenServer.call(__MODULE__, {:get, opts})
  end

  @spec push(map()) :: :ok
  def push(line), do: GenServer.cast(__MODULE__, {:push, line})

  @spec clear() :: :ok
  def clear, do: GenServer.cast(__MODULE__, :clear)

  @impl GenServer
  @spec init(term()) :: {:ok, [map()]}
  def init(_), do: {:ok, []}

  @impl GenServer
  @spec handle_call(:get | {:get, keyword()}, GenServer.from(), [map()]) ::
          {:reply, [map()], [map()]}
  def handle_call(:get, _from, lines), do: {:reply, lines, lines}

  def handle_call({:get, opts}, _from, lines) do
    serial = Keyword.get(opts, :serial)

    filtered =
      if serial,
        do: Enum.filter(lines, &(&1[:serial] == serial or &1["serial"] == serial)),
        else: lines

    {:reply, filtered, lines}
  end

  @impl GenServer
  @spec handle_cast({:push, map()} | :clear, [map()]) :: {:noreply, [map()]}
  def handle_cast({:push, line}, lines) do
    {:noreply, Enum.take([line | lines], @limit)}
  end

  def handle_cast(:clear, _lines), do: {:noreply, []}
end
