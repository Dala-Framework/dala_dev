defmodule DalaDev.Bench.Session do
  @moduledoc false

  alias DalaDev.Bench.{DeviceObserver, Logger, Probe, Reconnector}

  @spec tick(map(), map() | nil, struct(), map(), (-> struct()), (map() -> String.t())) ::
          {map() | nil, struct(), map()}
  def tick(observer, log, reconnector, opts, snapshot_fun, line_fun)
      when is_function(snapshot_fun, 0) and is_function(line_fun, 1) do
    elapsed_sec = System.monotonic_time(:second) - opts.start_time
    elapsed_min = Float.round(elapsed_sec / 60, 1)
    ts = time_string()

    observer = DeviceObserver.consume_messages(observer)
    probe = snapshot_fun.()
    probe = DeviceObserver.apply_to_probe(observer, probe)
    log = if log, do: Logger.append(log, probe), else: log

    line =
      line_fun.(%{
        ts: ts,
        elapsed_min: elapsed_min,
        elapsed_sec: elapsed_sec,
        probe: probe,
        fragment: Probe.format(probe),
        opts: opts
      })

    DalaDev.Output.info(line)

    reconnector = maybe_reconnect(reconnector, probe, opts[:node])
    {log, reconnector, observer}
  end

  @spec maybe_reconnect(struct(), struct(), atom() | nil) :: struct()
  def maybe_reconnect(reconnector, probe, node) do
    maybe_reconnect(reconnector, probe, node, &Node.connect/1)
  end

  @spec maybe_reconnect(struct(), struct(), atom() | nil, (atom() -> boolean() | term())) ::
          struct()
  def maybe_reconnect(reconnector, probe, node, connect_fun) when is_function(connect_fun, 1) do
    now_ms = System.monotonic_time(:millisecond)

    case Reconnector.tick(reconnector, probe, now_ms) do
      {:no_action, r} ->
        r

      {:attempt, r} ->
        if node && connect_fun.(node) do
          DalaDev.Output.success(
            "↻ reconnected to #{node} (attempt #{r.attempts}, total #{r.total_reconnects + 1})"
          )

          Reconnector.record_success(r)
        else
          r
        end
    end
  end

  @spec time_string() :: String.t()
  def time_string do
    {{_y, _m, _d}, {h, min, sec}} = :calendar.local_time()

    :io_lib.format("~2..0B:~2..0B:~2..0B", [h, min, sec])
    |> IO.iodata_to_binary()
  end
end
