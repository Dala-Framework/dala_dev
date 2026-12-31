defmodule DalaDev.CLI do
  @moduledoc """
  Shared argument-parsing helpers for dala_dev Mix tasks.

  Centralizes the argv normalization, `OptionParser` call, and output-mode
  configuration that would otherwise be repeated at the top of every task.
  """

  alias DalaDev.Output
  alias DalaDev.Utils

  @doc """
  Normalizes CLI arguments and parses them with `OptionParser.parse/2`.

  Accepts the same options as `OptionParser.parse/2` (`:switches`, `:strict`,
  `:aliases`). `nil` is treated as an empty argument list so tasks can pass
  `args || []` implicitly.

  Returns the same `{opts, positional, invalid}` tuple as `OptionParser.parse/2`.
  """
  @spec parse([String.t()] | nil, keyword()) ::
          {keyword(), [String.t()], [{String.t(), String.t() | nil}]}
  def parse(args, parser_opts) do
    args
    |> normalize()
    |> OptionParser.parse(parser_opts)
  end

  @doc """
  Normalizes CLI arguments and parses them with `OptionParser.parse!/2`.

  Same as `parse/2` but raises on invalid options, matching the strict parsing
  behavior used by some tasks.
  """
  @spec parse!([String.t()] | nil, keyword()) :: {keyword(), [String.t()]}
  def parse!(args, parser_opts) do
    args
    |> normalize()
    |> OptionParser.parse!(parser_opts)
  end

  @doc """
  Applies `--quiet` / `--json` / `--verbose` options to `DalaDev.Output`.
  """
  @spec configure_output(keyword()) :: :ok
  def configure_output(opts) do
    Output.configure(quiet: opts[:quiet], json: opts[:json], verbose: opts[:verbose])
  end

  defp normalize(args), do: Utils.normalize_cli_args(args || [])
end
