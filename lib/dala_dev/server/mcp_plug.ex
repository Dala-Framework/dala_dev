if Code.ensure_loaded?(Phoenix.LiveView) do
  defmodule DalaDev.Server.MCPPlug do
    @moduledoc false

    import Plug.Conn
    alias DalaDev.MCP.Protocol

    def init(opts), do: opts

    def call(%Plug.Conn{method: "POST", request_path: path} = conn, _opts)
        when path in ["/mcp", "/mcp/rpc"] do
      {:ok, body, conn} = read_body(conn)

      response =
        case JSON.decode(body) do
          {:ok, msg} ->
            Protocol.handle_message(msg)

          {:error, _} ->
            %{
              "jsonrpc" => "2.0",
              "id" => nil,
              "error" => %{"code" => -32700, "message" => "Parse error"}
            }
        end

      json(conn, response || %{"jsonrpc" => "2.0", "id" => nil, "result" => %{}})
    end

    def call(%Plug.Conn{method: "GET", request_path: "/mcp/sse"} = conn, _opts) do
      conn =
        conn
        |> put_resp_content_type("text/event-stream")
        |> put_resp_header("cache-control", "no-cache")
        |> put_resp_header("x-accel-buffering", "no")
        |> send_chunked(200)

      # Basic SSE endpoint: send an initial endpoint event and keep connection open.
      {:ok, conn} = chunk(conn, "event: endpoint\ndata: /mcp\n\n")
      stream_loop(conn)
    end

    def call(conn, _opts), do: conn

    defp stream_loop(conn) do
      receive do
        {:mcp_sse, payload} ->
          case chunk(conn, "event: message\ndata: #{JSON.encode!(payload)}\n\n") do
            {:ok, conn} -> stream_loop(conn)
            {:error, _} -> conn
          end
      after
        15_000 ->
          case chunk(conn, ": keepalive\n\n") do
            {:ok, conn} -> stream_loop(conn)
            {:error, _} -> conn
          end
      end
    end

    defp json(conn, payload) do
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, JSON.encode!(payload))
      |> halt()
    end
  end
end
