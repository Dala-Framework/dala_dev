defmodule Mix.Tasks.Dala.Otp do
  use Mix.Task

  @shortdoc "Manage prebuilt/local OTP runtime packages for Dala"

  @moduledoc """
  Manages mobile OTP runtime packages used by Dala.

  Supports all OTP targets: `android-arm64`, `android-arm32`, `ios-sim`, `ios-device`.

  ## Usage

      mix dala.otp                         # show OTP runtime cache status (default: status)
      mix dala.otp status [--target ID]     # show status for one or all targets
      mix dala.otp import --target ID --tarball PATH
      mix dala.otp build --target ID [--source PATH] [--out-dir PATH] [--scripts-dir PATH] [--no-cache]
      mix dala.otp clear [--target ID|all] [--yes]

  ## Options

    * `--target`   - OTP target (`android-arm64`, `android-arm32`, `ios-sim`, `ios-device`, or `all` for status/clear)
    * `--tarball`  - Local OTP runtime tarball path (import/provision source)
    * `--source`   - OTP source checkout path for build (defaults to `DALA_OTP_SOURCE` or `~/code/otp`)
    * `--out-dir`  - Build output directory (defaults to `DALA_OTP_LOCAL_OUT_DIR` or `/tmp`)
    * `--scripts-dir` - Directory containing release scripts (defaults to packaged/source scripts/release)
    * `--no-cache` - Build/package the tarball but do not extract/install it into `~/.dala/cache` (default: cache installed)
    * `--yes`      - Skip confirmation for clear

  ## Environment variables (still supported)

    * `DALA_CACHE_DIR`
    * `DALA_OTP_LOCAL_TARBALL_DIR`
    * `DALA_OTP_LOCAL_OUT_DIR`
    * `DALA_OTP_SOURCE`
    * `DALA_OTP_LOCAL_BUILD_FALLBACK`
    * `DALA_OTP_ARCHIVE_EXT`
  """

  alias DalaDev.OtpDownloader

  @switches [
    target: :string,
    tarball: :string,
    local_tarball: :string,
    source: :string,
    out_dir: :string,
    scripts_dir: :string,
    release_dir: :string,
    android_release_dir: :string,
    android_arm32_release_dir: :string,
    ios_sim_release_dir: :string,
    ios_device_release_dir: :string,
    yes: :boolean,
    force: :boolean,
    no_cache: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      DalaDev.CLI.configure_output([])
      {opts, argv, _} = DalaDev.CLI.parse(args, switches: @switches)

      action = List.first(argv) || "status"
      target = opts[:target] || Enum.at(argv, 1)

      case action do
        "status" ->
          do_status(target)

        "list" ->
          do_status(target)

        "import" ->
          do_import(target, opts)

        "build" ->
          do_build(target, opts)

        "clear" ->
          do_clear(target, opts)

        other ->
          Mix.raise(
            "Unknown dala.otp action #{inspect(other)}. Use: status, import, build, clear"
          )
      end
    end
  end

  defp do_status(nil), do: do_status("all")

  defp do_status(target) do
    target = normalize_target_arg(target)

    case OtpDownloader.status(target) do
      {:ok, entries} when is_list(entries) ->
        DalaDev.Output.info("")
        DalaDev.Output.step("Dala OTP runtime packages")
        DalaDev.Output.info("")

        Enum.each(entries, &print_status/1)
        DalaDev.Output.info("")

        DalaDev.Output.hint(
          "Use `mix dala.otp import --target <id> --tarball <path>` or `mix dala.otp build --target <id>`."
        )

      {:ok, entry} ->
        DalaDev.Output.info("")
        DalaDev.Output.step("Dala OTP runtime package")
        DalaDev.Output.info("")
        print_status(entry)

      {:error, reason} ->
        Mix.raise(reason)
    end
  end

  defp print_status(entry) do
    icon =
      case entry.status do
        :valid -> "●"
        :invalid -> "!"
        :missing -> "○"
      end

    DalaDev.Output.info("  #{icon} #{entry.id} (#{entry.status})")
    DalaDev.Output.info("    cache: #{entry.cache_dir}")
    DalaDev.Output.info("    tarball: #{entry.tarball}")

    if is_binary(entry[:validation_error]) and entry[:validation_error] != "" do
      DalaDev.Output.warn("    reason: #{entry.validation_error}")
    end
  end

  defp do_import(nil, _opts), do: Mix.raise("--target is required for import")

  defp do_import(target, opts) do
    tarball = opts[:tarball] || opts[:local_tarball]

    if !is_binary(tarball) or tarball == "" do
      Mix.raise("--tarball PATH is required for import")
    end

    case OtpDownloader.import_tarball(normalize_target_arg(target), tarball) do
      {:ok, dir} ->
        DalaDev.Output.success("Imported OTP runtime for #{target} into #{dir}")

      {:error, reason} ->
        Mix.raise(reason)
    end
  end

  defp do_build(nil, _opts), do: Mix.raise("--target is required for build")

  defp do_build(target, opts) do
    build_opts =
      []
      |> maybe_put(:otp_source, opts[:source])
      |> maybe_put(:local_out_dir, opts[:out_dir])
      |> maybe_put(:scripts_dir, opts[:scripts_dir])
      |> maybe_put_release_dirs(opts)
      |> Keyword.put(:cache, !opts[:no_cache])

    case OtpDownloader.build(normalize_target_arg(target), build_opts) do
      {:ok, %{cached?: false} = result} ->
        DalaDev.Output.success("Built OTP runtime for #{result.target} (cache install skipped)")
        DalaDev.Output.info("  tarball: #{result.tarball}")

        DalaDev.Output.hint(
          "Re-run without --no-cache to install this runtime into the local cache."
        )

      {:ok, result} ->
        DalaDev.Output.success("Built OTP runtime for #{result.target}")
        DalaDev.Output.info("  cache: #{result.cache_dir}")
        DalaDev.Output.info("  tarball: #{result.tarball}")

      {:error, reason} ->
        Mix.raise(reason)
    end
  end

  defp do_clear(nil, opts), do: do_clear("all", opts)

  defp do_clear(target, opts) do
    target = normalize_target_arg(target)

    if opts[:yes] || confirm_clear?(target) do
      case OtpDownloader.clear_cache(target) do
        :ok ->
          DalaDev.Output.success("Cleared OTP runtime cache for #{target}")

        {:ok, entries} ->
          DalaDev.Output.success("Cleared #{length(entries)} OTP runtime cache entries")
          Enum.each(entries, fn e -> DalaDev.Output.info("  - #{e.id}: #{e.cache_dir}") end)

        {:error, reason} ->
          Mix.raise(reason)
      end
    else
      DalaDev.Output.warn("Aborted.")
      :ok
    end
  end

  defp confirm_clear?(target) do
    prompt = "Clear OTP runtime cache for #{target}? [y/N] "
    answer = IO.gets(prompt)
    is_binary(answer) and String.trim(String.downcase(answer)) in ["y", "yes"]
  end

  defp normalize_target_arg("all"), do: :all
  defp normalize_target_arg(target), do: target

  defp maybe_put_release_dirs(build_opts, opts) do
    build_opts
    |> maybe_put(:android_release_dir, opts[:android_release_dir] || opts[:release_dir])
    |> maybe_put(
      :android_arm32_release_dir,
      opts[:android_arm32_release_dir] || opts[:release_dir]
    )
    |> maybe_put(:ios_sim_release_dir, opts[:ios_sim_release_dir] || opts[:release_dir])
    |> maybe_put(:ios_device_release_dir, opts[:ios_device_release_dir] || opts[:release_dir])
  end

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, _key, ""), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)
end
