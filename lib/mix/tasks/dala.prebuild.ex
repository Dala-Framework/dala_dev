defmodule Mix.Tasks.Dala.Prebuild do
  use Mix.Task

  @shortdoc "Prebuild missing native Dala artifacts"

  @moduledoc """
  Prebuilds missing native artifacts required by Dala native builds.

  This command is the canonical prebuild step used by build/deploy/install
  workflows. It currently prebuilds Android Dala Rust static libraries when
  they are missing.

  ## Options

    * `--android`   — prebuild Android native artifacts only
    * `--ios`       — select iOS (currently no native prebuild providers)
    * `--target`    — canonical native build environment (`android-emulator`, `android-device`, `ios-simulator`, `ios-device`)
    * `--abis`      — comma-separated Android ABIs to prebuild (default: arm64-v8a,armeabi-v7a; supported: arm64-v8a,armeabi-v7a,x86_64,x86)
    * `--quiet`     — suppress non-essential output
    * `--verbose`   — verbose output
    * `--json`      — emit machine-readable JSON summary

  ## Examples

      mix dala.prebuild
      mix dala.prebuild --android
      mix dala.prebuild --android --target android-emulator
      mix dala.prebuild --android --abis arm64-v8a,x86_64
      mix dala.prebuild --android --json
  """

  alias DalaDev.Prebuild

  @switches [
    android: :boolean,
    ios: :boolean,
    quiet: :boolean,
    verbose: :boolean,
    json: :boolean,
    abis: :string,
    target: :string
  ]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, _, _} = DalaDev.CLI.parse(args, switches: @switches)
      DalaDev.CLI.configure_output(opts)

      platforms = resolve_platforms(opts)
      project_dir = File.cwd!()
      prebuild_opts = build_prebuild_opts(opts)

      {status, report} =
        DalaDev.Output.timed("Prebuilding native artifacts", fn ->
          run_prebuild(project_dir, platforms, prebuild_opts)
        end)

      payload = report_payload(report)

      if opts[:json] do
        DalaDev.Output.json(payload)
      else
        render_report(report)
      end

      case status do
        :ok -> :ok
        :error -> Mix.raise("Native prebuild failed")
      end
    end
  end

  defp resolve_platforms(opts) do
    case Enum.filter([{:android, opts[:android]}, {:ios, opts[:ios]}], fn {_k, v} -> v end) do
      [] ->
        case platform_from_target(opts[:target]) do
          nil -> DalaDev.Prebuild.default_platforms(File.cwd!(), [])
          platform -> [platform]
        end

      selected ->
        Enum.map(selected, &elem(&1, 0))
    end
  end

  defp platform_from_target(nil), do: nil
  defp platform_from_target("android-" <> _), do: :android
  defp platform_from_target("ios-" <> _), do: :ios
  defp platform_from_target(_), do: nil

  defp run_prebuild(project_dir, platforms, prebuild_opts) do
    hook = Application.get_env(:dala_dev, :prebuild_task_hooks, %{})[:run]

    cond do
      is_function(hook, 2) -> hook.(project_dir, platforms)
      is_function(hook, 1) -> hook.(platforms)
      true -> Prebuild.run([project_dir: project_dir, platforms: platforms] ++ prebuild_opts)
    end
  end

  defp build_prebuild_opts(opts) do
    abis_opts =
      case opts[:abis] do
        nil ->
          []

        abis when is_binary(abis) ->
          parsed =
            abis
            |> String.split(",", trim: true)
            |> Enum.map(&String.trim/1)
            |> Enum.reject(&(&1 == ""))

          [android_abis: parsed]
      end

    case opts[:target] do
      nil -> abis_opts
      target -> Keyword.put(abis_opts, :target, target)
    end
  end

  defp render_report(report) do
    Enum.each(report.items, fn item ->
      case item.status do
        :ok -> DalaDev.Output.success(item.message)
        :built -> DalaDev.Output.success(item.message <> detail_suffix(item))
        :skipped -> DalaDev.Output.info(item.message)
        :error -> render_error(item)
      end
    end)
  end

  defp render_error(item) do
    DalaDev.Output.error(item.message)

    if is_binary(item.detail) and item.detail != "" do
      DalaDev.Output.info(item.detail)
    end

    Enum.each(item.remediation || [], fn line -> DalaDev.Output.hint(line) end)
  end

  defp detail_suffix(%{detail: detail}) when is_binary(detail) and detail != "",
    do: " (#{detail})"

  defp detail_suffix(_), do: ""

  defp report_payload(report) do
    %{
      "ok" => report.ok,
      "status" => Atom.to_string(report.status),
      "items" => Enum.map(report.items, &item_payload/1),
      "errors" => Enum.map(report.errors, &item_payload/1)
    }
  end

  defp item_payload(item) do
    %{
      "platform" => item.platform && Atom.to_string(item.platform),
      "kind" => item.kind && to_string(item.kind),
      "status" => item.status && Atom.to_string(item.status),
      "message" => item.message,
      "detail" => item.detail,
      "remediation" => item.remediation || [],
      "path" => item.path
    }
  end
end
