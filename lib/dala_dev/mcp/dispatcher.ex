defmodule DalaDev.MCP.Dispatcher do
  @moduledoc """
  Dispatches MCP tool calls to DalaDev handlers.
  """

  alias DalaDev.MCP.{Jobs, Registry, Result, Tool}

  @spec list_tools() :: [map()]
  def list_tools do
    Registry.list() |> Enum.map(&Tool.to_mcp/1)
  end

  @spec call(String.t(), map(), keyword()) :: {:ok, map()} | {:error, map()}
  def call(name, args \\ %{}, opts \\ [])

  def call(name, args, opts) when is_binary(name) and is_map(args) do
    case Registry.fetch(name) do
      nil ->
        {:error, Result.error("Unknown tool: #{name}", id: "mcp.tool.unknown", data: %{tool: name})}

      %Tool{} = tool ->
        invoke(tool, args, opts)
    end
  end

  def call(name, _args, _opts) do
    {:error, Result.error("Invalid tool call for #{inspect(name)}", id: "mcp.tool.invalid_call")}
  end

  defp invoke(%Tool{safety: :confirm} = tool, args, _opts) do
    if requires_confirm?(tool, args) and not confirmed?(args) do
      {:error,
       Result.error("Destructive action requires explicit confirmation",
         id: "mcp.confirm.required",
         detail: "Set confirm=true to proceed with #{tool.name}.",
         data: %{tool: tool.name, command: tool.command}
       )}
    else
      do_invoke(tool, args)
    end
  end

  defp invoke(tool, args, _opts), do: do_invoke(tool, args)

  defp do_invoke(%Tool{mode: :job} = tool, args) do
    case Jobs.start(fn -> run_handler(tool, args) end, tool: tool.name, meta: %{command: tool.command}) do
      {:ok, job} -> {:ok, Result.job(job)}
      {:error, reason} -> {:error, Result.error(reason, id: "mcp.job.start_failed", data: %{tool: tool.name})}
    end
  end

  defp do_invoke(%Tool{} = tool, args) do
    case run_handler(tool, args) do
      {:ok, data} -> {:ok, Result.ok(data)}
      {:error, %{} = err} -> {:error, normalize_error(err)}
      {:error, reason} -> {:error, Result.error(reason, data: %{tool: tool.name})}
      other -> {:ok, Result.ok(other)}
    end
  end

  defp run_handler(%Tool{handler: handler}, args) when is_function(handler, 1) do
    handler.(args)
  rescue
    e ->
      {:error, Result.error(Exception.message(e), id: "mcp.tool.exception", data: %{exception: e.__struct__ |> inspect()})}
  catch
    kind, reason ->
      {:error, Result.error(Exception.format(kind, reason, __STACKTRACE__), id: "mcp.tool.crash")}
  end

  defp normalize_error(%{"ok" => false} = err), do: err
  defp normalize_error(%{ok: false} = err), do: Result.normalize(err)
  defp normalize_error(other) when is_map(other), do: Result.error(inspect(other), data: other)
  defp normalize_error(other), do: Result.error(other)

  defp requires_confirm?(%Tool{name: "dala_cache"}, args) do
    action = Map.get(args, "action", "show")
    action in ["clean", "clear", "delete"]
  end

  defp requires_confirm?(%Tool{name: "dala_reset"}, args) do
    truthy?(Map.get(args, "data") || Map.get(args, :data))
  end

  defp requires_confirm?(%Tool{name: "dala_otp"}, args) do
    Map.get(args, "action") == "clear"
  end

  defp requires_confirm?(%Tool{safety: :confirm}, _args), do: true
  defp requires_confirm?(_tool, _args), do: false

  defp confirmed?(args) do
    truthy?(Map.get(args, "confirm") || Map.get(args, :confirm))
  end

  defp truthy?(true), do: true
  defp truthy?("true"), do: true
  defp truthy?(1), do: true
  defp truthy?(_), do: false
end
