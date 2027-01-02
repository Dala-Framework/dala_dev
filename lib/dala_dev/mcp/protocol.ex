defmodule DalaDev.MCP.Protocol do
  @moduledoc """
  Minimal MCP JSON-RPC protocol handling for DalaDev.
  """

  alias DalaDev.MCP.{Dispatcher, Jobs, Result}

  @protocol_version "2024-11-05"
  @server_name "dala_dev_mcp"
  @server_version Mix.Project.config()[:version] || "0.0.0"

  @spec handle_message(map()) :: map() | nil
  def handle_message(%{"jsonrpc" => "2.0"} = msg) do
    id = Map.get(msg, "id")
    method = Map.get(msg, "method")
    params = Map.get(msg, "params", %{})

    cond do
      is_nil(method) ->
        error_response(id, -32600, "Invalid Request")

      String.starts_with?(method, "notifications/") ->
        nil

      method == "initialize" ->
        ok_response(id, %{
          "protocolVersion" => @protocol_version,
          "capabilities" => %{"tools" => %{"listChanged" => false}},
          "serverInfo" => %{"name" => @server_name, "version" => @server_version}
        })

      method == "ping" ->
        ok_response(id, %{})

      method == "tools/list" ->
        ok_response(id, %{"tools" => Dispatcher.list_tools()})

      method == "tools/call" ->
        handle_tool_call(id, params)

      method == "jobs/status" ->
        handle_job(id, params, :status)

      method == "jobs/output" ->
        handle_job(id, params, :output)

      method == "jobs/cancel" ->
        handle_job(id, params, :cancel)

      method == "jobs/list" ->
        ok_response(id, %{"jobs" => Jobs.list()})

      true ->
        if id, do: error_response(id, -32601, "Method not found: #{method}"), else: nil
    end
  end

  def handle_message(_other), do: error_response(nil, -32600, "Invalid Request")

  @spec handle_json(String.t()) :: String.t() | nil
  def handle_json(line) when is_binary(line) do
    case JSON.decode(line) do
      {:ok, msg} ->
        msg |> handle_message() |> encode_response()

      {:error, _} ->
        nil |> error_response(-32700, "Parse error") |> encode_response()
    end
  end

  defp handle_tool_call(id, params) when is_map(params) do
    name = Map.get(params, "name")
    args = Map.get(params, "arguments", %{})

    case Dispatcher.call(name, args) do
      {:ok, result} ->
        ok_response(id, %{
          "content" => [%{"type" => "text", "text" => JSON.encode!(result)}],
          "structuredContent" => result,
          "isError" => result["ok"] == false
        })

      {:error, err} ->
        ok_response(id, %{
          "content" => [%{"type" => "text", "text" => JSON.encode!(err)}],
          "structuredContent" => err,
          "isError" => true
        })
    end
  end

  defp handle_tool_call(id, _), do: error_response(id, -32602, "Invalid params")

  defp handle_job(id, params, action) do
    job_id = Map.get(params || %{}, "job_id") || Map.get(params || %{}, "id")

    result =
      case action do
        :status -> Jobs.status(job_id)
        :output -> Jobs.output(job_id)
        :cancel -> Jobs.cancel(job_id)
      end

    case result do
      {:ok, job} ->
        ok_response(id, %{"job" => job})

      {:error, :not_found} ->
        ok_response(id, %{
          "content" => [
            %{
              "type" => "text",
              "text" =>
                JSON.encode!(
                  Result.error("Job not found", id: "mcp.job.not_found", data: %{job_id: job_id})
                )
            }
          ],
          "structuredContent" =>
            Result.error("Job not found", id: "mcp.job.not_found", data: %{job_id: job_id}),
          "isError" => true
        })
    end
  end

  defp ok_response(id, result), do: %{"jsonrpc" => "2.0", "id" => id, "result" => result}

  defp error_response(id, code, message) do
    %{"jsonrpc" => "2.0", "id" => id, "error" => %{"code" => code, "message" => message}}
  end

  defp encode_response(nil), do: nil
  defp encode_response(msg), do: JSON.encode!(msg)
end
