defmodule DalaDev.Diagnostics do
  @moduledoc """
  Aggregation, rendering, JSON, and exit-status helpers for lists of
  `DalaDev.Diagnostic` structs.
  """

  alias DalaDev.{Diagnostic, Output}

  @type t :: Diagnostic.t()

  @doc "Counts diagnostics by severity."
  @spec counts([Diagnostic.t()]) :: %{
          ok: non_neg_integer(),
          warn: non_neg_integer(),
          error: non_neg_integer()
        }
  def counts(diagnostics) when is_list(diagnostics) do
    Enum.reduce(diagnostics, %{ok: 0, warn: 0, error: 0}, fn
      %Diagnostic{severity: severity}, acc when severity in [:ok, :warn, :error] ->
        Map.update!(acc, severity, &(&1 + 1))

      _, acc ->
        acc
    end)
  end

  @doc "Returns true when at least one error diagnostic is present."
  @spec any_error?([Diagnostic.t()]) :: boolean()
  def any_error?(diagnostics) when is_list(diagnostics) do
    Enum.any?(diagnostics, &Diagnostic.error?/1)
  end

  @doc "Returns true when diagnostics contain warnings but no errors."
  @spec warning_only?([Diagnostic.t()]) :: boolean()
  def warning_only?(diagnostics) do
    c = counts(diagnostics)
    c.warn > 0 and c.error == 0
  end

  @doc "Converts diagnostics to JSON-ready maps."
  @spec to_map([Diagnostic.t()]) :: [map()]
  def to_map(diagnostics) when is_list(diagnostics) do
    Enum.map(diagnostics, &Diagnostic.to_map/1)
  end

  @doc "Encodes diagnostics as a JSON array."
  @spec to_json([Diagnostic.t()]) :: String.t()
  def to_json(diagnostics), do: diagnostics |> to_map() |> Jason.encode!()

  @doc """
  Prints diagnostics in human-readable form.

  Options:
    * `:verbose` — include detail, command data, and log paths
    * `:include_ok` — print successful diagnostics too (default true)
  """
  @spec render([Diagnostic.t()], keyword()) :: :ok
  def render(diagnostics, opts \\ []) when is_list(diagnostics) do
    verbose = Keyword.get(opts, :verbose, Output.verbose?())
    include_ok = Keyword.get(opts, :include_ok, true)

    Enum.each(diagnostics, fn diagnostic ->
      render_one(diagnostic, verbose, include_ok)
    end)

    :ok
  end

  @doc "Emits one diagnostic."
  @spec render_one(Diagnostic.t(), boolean(), boolean()) :: :ok
  def render_one(%Diagnostic{} = d, verbose \\ Output.verbose?(), include_ok \\ true) do
    cond do
      # Quiet is errors-only: warnings/successes are informational and their
      # remediation must not leak into error-only output.
      Output.quiet?() and d.severity != :error ->
        :ok

      d.severity == :ok ->
        if include_ok do
          Output.success(label_with_detail(d, false))
          render_detail(d, verbose)
          if verbose, do: render_evidence(d)
        end

        :ok

      d.severity == :warn ->
        Output.warn(label_with_detail(d, false))
        render_detail(d, verbose)
        render_remediation(d)
        if verbose, do: render_evidence(d)
        :ok

      d.severity == :error ->
        Output.error(label_with_detail(d, false))
        render_detail(d, verbose)
        render_remediation(d)
        if verbose, do: render_evidence(d)
        :ok
    end
  end

  @doc "Writes a single JSON document to stdout (or diagnostics alone)."
  @spec emit_json(term()) :: :ok
  def emit_json(payload), do: Output.json(payload)

  @doc """
  Raises `Mix.Error` when any error-severity diagnostic exists. Warnings do
  not raise. Returns `:ok` otherwise.
  """
  @spec fail_if_errors!([Diagnostic.t()], keyword()) :: :ok
  def fail_if_errors!(diagnostics, opts \\ []) do
    c = counts(diagnostics)

    if c.error > 0 do
      warn_suffix = if c.warn > 0, do: ", #{c.warn} warning(s)", else: ""
      message = Keyword.get(opts, :message, "#{c.error} check(s) failed#{warn_suffix}")
      Mix.raise(message)
    else
      :ok
    end
  end

  defp label_with_detail(%Diagnostic{summary: summary}, _include_detail), do: summary

  # Short single-line details (versions, paths, statuses) are shown inline in
  # human mode. Multi-line command excerpts are verbose-only.
  defp render_detail(%Diagnostic{detail: detail}, verbose)
       when is_binary(detail) and detail != "" do
    cond do
      verbose ->
        Enum.each(String.split(detail, "\n"), fn line -> Output.info("    #{line}") end)

      not String.contains?(detail, "\n") ->
        Output.info("  #{detail}")

      true ->
        :ok
    end
  end

  defp render_detail(_diagnostic, _verbose), do: :ok

  defp render_remediation(%Diagnostic{remediation: nil}), do: :ok

  defp render_remediation(%Diagnostic{remediation: list}) do
    Enum.each(list, fn fix -> Output.hint(fix) end)
  end

  defp render_evidence(%Diagnostic{} = d) do
    data = d.data || %{}

    command =
      data[:command] || data["command"] || data[:cmd] || data["cmd"] ||
        format_command(data[:cmd], data[:args])

    if is_binary(command) and command != "" do
      Output.info("    command: #{command}")
    end

    if is_binary(d.log_path) and d.log_path != "" do
      Output.info("    log: #{d.log_path}")
    end
  end

  defp format_command(cmd, args) when is_binary(cmd) and is_list(args),
    do: Enum.join([cmd | Enum.map(args, &to_string/1)], " ")

  defp format_command(_, _), do: nil
end
