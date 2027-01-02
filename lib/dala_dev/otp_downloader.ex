defmodule DalaDev.OtpDownloader do
  @moduledoc """
  Downloads and caches pre-built OTP releases from GitHub for Android and iOS simulator.

  Artifacts are cached at `~/.dala/cache/` and reused across projects.

  ## Cache Validation

  A valid OTP directory must contain at least one `erts-*` subdirectory.
  iOS device tarballs have additional requirements (see `ios_device_extras_present?/1`).
  """

  @otp_hash "73ba6e0f"
  @release_tag "otp-#{@otp_hash}"
  @base_url "https://github.com/Dala-Framework/dala/releases/download/#{@release_tag}"
  @default_archive_ext "tar.lz"

  @android_name "otp-android-#{@otp_hash}"
  @android_arm32_name "otp-android-arm32-#{@otp_hash}"
  @ios_sim_name "otp-ios-sim-#{@otp_hash}"
  @ios_device_name "otp-ios-device-#{@otp_hash}"

  @targets %{
    "android-arm64" => %{
      id: "android-arm64",
      name: @android_name,
      platform: :android,
      abi: "arm64-v8a"
    },
    "android-arm32" => %{
      id: "android-arm32",
      name: @android_arm32_name,
      platform: :android,
      abi: "armeabi-v7a"
    },
    "ios-sim" => %{id: "ios-sim", name: @ios_sim_name, platform: :ios},
    "ios-device" => %{id: "ios-device", name: @ios_device_name, platform: :ios}
  }
  @target_order ["android-arm64", "android-arm32", "ios-sim", "ios-device"]

  @type target_id :: String.t()

  @doc "Returns supported OTP runtime target ids in canonical order."
  @spec targets() :: [target_id()]
  def targets, do: @target_order

  @doc "Returns metadata for a supported OTP runtime target."
  @spec target_info(target_id() | atom()) :: {:ok, map()} | {:error, String.t()}
  def target_info(target) do
    with {:ok, id} <- normalize_target(target) do
      entry = Map.fetch!(@targets, id)
      dir = cache_dir(entry.name)

      {:ok,
       Map.merge(entry, %{
         tarball: tarball_name(entry.name),
         cache_dir: dir,
         cache_base: cache_base_dir()
       })}
    end
  end

  @doc "Returns cache status for one target or all targets."
  @spec status(target_id() | atom() | :all) :: {:ok, map() | [map()]} | {:error, String.t()}
  def status(:all) do
    {:ok,
     Enum.map(@target_order, fn id ->
       {:ok, info} = status(id)
       info
     end)}
  end

  def status(target) do
    with {:ok, info} <- target_info(target) do
      {state, reason} =
        cond do
          not File.exists?(info.cache_dir) ->
            {:missing, nil}

          true ->
            case validate_otp_dir(info.cache_dir, info.name) do
              :ok ->
                {:valid, nil}

              {:error, reason} ->
                if File.dir?(info.cache_dir), do: {:invalid, reason}, else: {:missing, nil}
            end
        end

      {:ok,
       Map.merge(info, %{
         status: state,
         present?: state != :missing,
         valid?: state == :valid,
         validation_error: reason
       })}
    end
  end

  @doc "Clears cached OTP runtime for one target or all supported OTP targets."
  @spec clear_cache(target_id() | atom() | :all) :: :ok | {:ok, [map()]} | {:error, String.t()}
  def clear_cache(:all) do
    results =
      Enum.map(@target_order, fn id ->
        with :ok <- clear_cache(id), {:ok, info} <- target_info(id) do
          {:ok, Map.put(info, :cleared?, true)}
        end
      end)

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil -> {:ok, Enum.map(results, fn {:ok, m} -> m end)}
      {:error, _} = err -> err
    end
  end

  def clear_cache(target) do
    with {:ok, info} <- target_info(target) do
      if File.exists?(info.cache_dir), do: File.rm_rf!(info.cache_dir)
      :ok
    end
  end

  @doc """
  Imports a local OTP runtime tarball into the normal cache location for `target`.

  The tarball is extracted and validated for the selected target. On failure, any
  partial cache entry is removed.
  """
  @spec import_tarball(target_id() | atom(), String.t(), keyword()) ::
          {:ok, String.t()} | {:error, term()}
  def import_tarball(target, tarball_path, _opts \\ []) do
    target_label = if is_binary(target), do: target, else: inspect(target)

    with {:ok, info} <- target_info(target),
         :ok <- validate_import_source(tarball_path),
         {:ok, _dir} <- extract_local_tarball(tarball_path, info.cache_dir, info.name) do
      {:ok, info.cache_dir}
    else
      {:error, reason} ->
        # extract_local_tarball already cleans up dest_dir on its own failures.
        {:error, "OTP import failed for #{target_label}: #{format_reason(reason)}"}
    end
  end

  @doc """
  Builds and packages an OTP runtime for `target` from local source, then stores it
  in the normal Dala OTP cache location by default.

  Pass `cache: false` (or `--no-cache` in `mix dala.otp build`) to skip cache
  extraction/install and keep only the built tarball.
  """
  @spec build(target_id() | atom(), keyword()) :: {:ok, map()} | {:error, term()}
  def build(target, opts \\ []) do
    target_label = if is_binary(target), do: target, else: inspect(target)
    install_cache? = Keyword.get(opts, :cache, true)

    with {:ok, info} <- target_info(target),
         {:ok, plan} <- local_build_plan(info.name, info.tarball, opts),
         {:ok, tarball_path} <- run_local_build_plan(plan, opts),
         {:ok, cache_dir} <- maybe_install_built_cache(install_cache?, tarball_path, info) do
      {:ok,
       %{
         target: info.id,
         cache_dir: cache_dir,
         cached?: install_cache?,
         tarball: tarball_path
       }}
    else
      {:error, reason} ->
        {:error, "OTP build failed for #{target_label}: #{format_reason(reason)}"}
    end
  end

  defp maybe_install_built_cache(true, tarball_path, info) do
    with {:ok, _dir} <- extract_local_tarball(tarball_path, info.cache_dir, info.name) do
      {:ok, info.cache_dir}
    end
  end

  defp maybe_install_built_cache(false, _tarball_path, _info), do: {:ok, nil}

  defp validate_import_source(tarball_path) when is_binary(tarball_path) do
    cond do
      not File.exists?(tarball_path) ->
        {:error, "OTP tarball not found: #{tarball_path}"}

      not File.regular?(tarball_path) ->
        {:error, "OTP tarball path is not a file: #{tarball_path}"}

      true ->
        :ok
    end
  end

  defp validate_import_source(_), do: {:error, "OTP tarball path must be a string"}

  defp normalize_target(target) when is_atom(target), do: normalize_target(Atom.to_string(target))

  defp normalize_target(target) when is_binary(target) do
    case target do
      "all" ->
        {:error, "target \"all\" is only valid for status/clear commands"}

      "android-arm64" ->
        {:ok, target}

      "arm64-v8a" ->
        {:ok, "android-arm64"}

      "android" ->
        {:ok, "android-arm64"}

      "android-arm32" ->
        {:ok, target}

      "armeabi-v7a" ->
        {:ok, "android-arm32"}

      "ios-sim" ->
        {:ok, target}

      "ios_sim" ->
        {:ok, "ios-sim"}

      "ios-device" ->
        {:ok, target}

      "ios_device" ->
        {:ok, "ios-device"}

      other ->
        if Map.has_key?(@targets, other) do
          {:ok, other}
        else
          {:error,
           "unknown OTP target #{inspect(other)}. Supported targets: #{Enum.join(@target_order, ", ")}"}
        end
    end
  end

  defp normalize_target(other), do: {:error, "invalid OTP target: #{inspect(other)}"}

  defp archive_ext do
    System.get_env("DALA_OTP_ARCHIVE_EXT") || @default_archive_ext
  end

  defp tarball_name(base), do: "#{base}.#{archive_ext()}"

  @fallback_env "DALA_OTP_LOCAL_BUILD_FALLBACK"

  @doc """
  Ensures the Android OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.

  ## Parameters

  - `abi`: Android ABI (default: "arm64-v8a").
  """
  @spec ensure_android(String.t(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_android(abi \\ "arm64-v8a", opts \\ []) do
    override = Keyword.get(opts, :runtime_dir) || Keyword.get(opts, :otp_dir_override)

    with {:ok, target} <- android_target_for_abi(abi) do
      case override do
        dir when is_binary(dir) and dir != "" -> validate_override_dir(dir, target.name)
        _ -> ensure(target.name, tarball_name(target.name), opts)
      end
    else
      {:error, :no_prebuilt_target} ->
        case override do
          dir when is_binary(dir) and dir != "" ->
            case android_name_for_abi(abi) do
              {:ok, name} -> validate_override_dir(dir, name)
              {:error, reason} -> {:error, reason}
            end

          _ ->
            {:error,
             "No prebuilt OTP runtime is available for Android ABI #{abi}. " <>
               "Provide an explicit runtime path override (opts :runtime_dir/:otp_dir_override) " <>
               "or build/provision a local runtime and pass its path."}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Ensures the iOS simulator OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.
  """
  @spec ensure_ios_sim(keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_ios_sim(opts \\ []) do
    ensure(@ios_sim_name, tarball_name(@ios_sim_name), opts)
  end

  @doc """
  Ensures the iOS device OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.
  """
  @spec ensure_ios_device(keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_ios_device(opts \\ []) do
    ensure(@ios_device_name, tarball_name(@ios_device_name), opts)
  end

  @doc "Returns the cached Android OTP directory path (may not exist yet)."
  @spec android_otp_dir(String.t()) :: String.t()
  def android_otp_dir(abi \\ "arm64-v8a") do
    case android_name_for_abi(abi) do
      {:ok, name} -> cache_dir(name)
      {:error, reason} -> raise ArgumentError, reason
    end
  end

  @doc false
  @spec android_target_for_abi(String.t()) :: {:ok, map()} | {:error, term()}
  def android_target_for_abi(abi) do
    case abi do
      "arm64-v8a" ->
        {:ok, %{id: "android-arm64", name: @android_name, abi: abi}}

      "armeabi-v7a" ->
        {:ok, %{id: "android-arm32", name: @android_arm32_name, abi: abi}}

      "x86_64" ->
        {:error, :no_prebuilt_target}

      "x86" ->
        {:error, :no_prebuilt_target}

      other ->
        {:error,
         "unsupported Android ABI #{inspect(other)}. Supported ABIs: arm64-v8a, armeabi-v7a, x86_64, x86"}
    end
  end

  @doc false
  @spec android_name_for_abi(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def android_name_for_abi("arm64-v8a"), do: {:ok, @android_name}
  def android_name_for_abi("armeabi-v7a"), do: {:ok, @android_arm32_name}
  def android_name_for_abi("x86_64"), do: {:ok, "otp-android-x86_64-#{@otp_hash}"}
  def android_name_for_abi("x86"), do: {:ok, "otp-android-x86-#{@otp_hash}"}

  def android_name_for_abi(other),
    do:
      {:error,
       "unsupported Android ABI #{inspect(other)}. Supported ABIs: arm64-v8a, armeabi-v7a, x86_64, x86"}

  defp validate_override_dir(dir, name) do
    case validate_otp_dir(dir, name) do
      :ok -> {:ok, dir}
      {:error, reason} -> {:error, "OTP runtime override path is invalid (#{dir}): #{reason}"}
    end
  end

  @doc "Returns the cached iOS simulator OTP directory path (may not exist yet)."
  @spec ios_sim_otp_dir() :: String.t()
  def ios_sim_otp_dir, do: cache_dir(@ios_sim_name)

  @doc "Returns the cached iOS device OTP directory path (may not exist yet)."
  @spec ios_device_otp_dir() :: String.t()
  def ios_device_otp_dir, do: cache_dir(@ios_device_name)

  @doc false
  @spec ios_sim_arch_triple(String.t()) :: String.t() | nil
  def ios_sim_arch_triple("arm64"), do: "aarch64-apple-iossimulator"
  def ios_sim_arch_triple("x86_64"), do: "x86_64-apple-iossimulator"
  def ios_sim_arch_triple(_), do: nil

  @doc false
  @spec validate_ios_sim_arch(String.t(), String.t()) :: :ok | {:error, map() | String.t()}
  def validate_ios_sim_arch(otp_dir, "universal") do
    with :ok <- validate_ios_sim_arch(otp_dir, "arm64"),
         :ok <- validate_ios_sim_arch(otp_dir, "x86_64") do
      :ok
    end
  end

  def validate_ios_sim_arch(otp_dir, arch) when arch in ["arm64", "x86_64"] do
    triple = ios_sim_arch_triple(arch)
    expected = Path.join([otp_dir, "usr", "include", triple])

    cond do
      File.dir?(expected) ->
        :ok

      ios_sim_arch_present?(otp_dir, triple) ->
        :ok

      true ->
        {:error,
         %{
           arch: arch,
           triple: triple,
           expected_include_path: expected,
           message:
             "iOS simulator OTP runtime is missing required #{arch} (#{triple}) includes at #{expected}. " <>
               "Provision/select an OTP runtime built for #{arch} or pass an explicit runtime override."
         }}
    end
  end

  def validate_ios_sim_arch(_otp_dir, arch) do
    {:error,
     %{
       arch: arch,
       triple: nil,
       expected_include_path: nil,
       message:
         "unsupported iOS simulator architecture #{inspect(arch)}. Supported: arm64, x86_64, universal"
     }}
  end

  defp ios_sim_arch_present?(otp_dir, triple) do
    patterns = [
      Path.join([otp_dir, "usr", "include", triple, "*"]),
      Path.join([otp_dir, "erts-*", "include", "*#{triple}*"]),
      Path.join([otp_dir, "lib", "*#{triple}*"]),
      Path.join([otp_dir, "**", "*#{triple}*"])
    ]

    Enum.any?(patterns, fn p -> Path.wildcard(p) != [] end)
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp ensure(name, tarball, opts) do
    dir = cache_dir(name)

    if valid_otp_dir?(dir, name) do
      {:ok, dir}
    else
      # Remove stale/incomplete directory before re-downloading.
      # Two cases here:
      #   1. previous download attempt failed mid-extraction (Nix curl, flaky net)
      #   2. cached tarball predates a schema change — e.g. iOS device tarball
      #      now ships EPMD source under `erts/epmd/src/`. Re-download picks up
      #      the new asset at the same URL (same OTP hash, new revision uploaded).
      if File.dir?(dir), do: File.rm_rf!(dir)

      case download_and_extract(name, tarball, dir, opts) do
        {:ok, _} = ok ->
          ok

        {:error, download_reason} = err ->
          if local_fallback_enabled?(opts) do
            case local_provision(name, tarball, dir, download_reason, opts) do
              {:ok, _} = ok ->
                ok

              {:error, fallback_reason} ->
                {:error, format_combined_error(download_reason, fallback_reason)}
            end
          else
            err
          end
      end
    end
  end

  # A valid extracted OTP dir must contain at least one erts-* subdirectory.
  # The iOS device tarball additionally must ship EPMD source files at
  # `erts/epmd/src/`, because `build_device.sh` static-links EPMD into the app
  # and there's no other place to source those .c files from. Older tarballs
  # (without source) extract cleanly but fail at iOS device build time with
  # `clang: no such file or directory: epmd.c` — so we treat them as invalid
  # and force a re-download to pick up the schema-bumped asset.
  # Android tarballs must also contain 16 KB ELF-aligned ERTS helper executables
  # (erl_child_setup, epmd, inet_gethost) because they are packaged as APK
  # jniLibs and Android 15+/Google Play requires 16 KB page-size compatibility.
  @doc false
  @spec valid_otp_dir?(String.t(), String.t()) :: boolean()
  def valid_otp_dir?(dir, name) do
    match?(:ok, validate_otp_dir(dir, name))
  end

  @doc false
  @spec validate_otp_dir(String.t(), String.t()) :: :ok | {:error, String.t()}
  def validate_otp_dir(dir, name) do
    base_valid? = File.dir?(dir) and Path.wildcard(Path.join(dir, "erts-*")) != []

    cond do
      not base_valid? ->
        {:error, missing_erts_reason(dir)}

      String.starts_with?(name, "otp-ios-device-") ->
        if ios_device_extras_present?(dir) do
          :ok
        else
          {:error,
           "OTP runtime is missing required iOS device EPMD source files in #{dir}. " <>
             "Re-download or re-import a valid ios-device OTP tarball (`mix dala.otp build --target ios-device --otp-source <otp>`)."}
        end

      String.starts_with?(name, "otp-android-") ->
        case DalaDev.AndroidElf.android_otp_16kb_issue(dir, target: android_target_for_name(name)) do
          nil -> :ok
          reason -> {:error, reason}
        end

      true ->
        :ok
    end
  end

  @doc false
  @spec ios_device_extras_present?(String.t()) :: boolean()
  def ios_device_extras_present?(dir) do
    # `build_device.sh` static-links EPMD into the iOS app — it needs both the
    # .c sources AND the headers they #include (`epmd.h`, `epmd_int.h` — also
    # in erts/epmd/src/). A tarball missing the headers extracts cleanly but
    # fails at clang time with `'epmd.h' file not found`, so we treat it as
    # invalid and force re-download.
    Enum.all?(
      ~w[
        erts/epmd/src/epmd.c
        erts/epmd/src/epmd_srv.c
        erts/epmd/src/epmd_cli.c
        erts/epmd/src/epmd.h
        erts/epmd/src/epmd_int.h
      ],
      fn rel -> File.exists?(Path.join(dir, rel)) end
    )
  end

  defp missing_erts_reason(dir) do
    "OTP extraction produced no erts-* directory in #{dir}.\n" <>
      "       The tarball may have an unexpected layout.\n" <>
      "       Run `mix dala.doctor` for diagnosis, or report at https://github.com/ohhi-vn/dala/issues"
  end

  defp android_target_for_name("otp-android-arm32-" <> _), do: "android-arm32"
  defp android_target_for_name("otp-android-x86_64-" <> _), do: "android-x86_64"
  defp android_target_for_name("otp-android-x86-" <> _), do: "android-x86"
  defp android_target_for_name("otp-android-" <> _), do: "android-arm64"
  defp android_target_for_name(_), do: nil

  defp cache_dir(name) do
    base =
      System.get_env("DALA_CACHE_DIR") ||
        Path.join([System.get_env("HOME"), ".dala", "cache"])

    Path.join(base, name)
  end

  defp download_and_extract(name, tarball, dest_dir, opts) do
    url = "#{@base_url}/#{tarball}"
    tmp_file = Path.join(System.tmp_dir!(), tarball)

    DalaDev.Output.info("  Downloading #{name} OTP release...")
    DalaDev.Output.info("  URL: #{url}")

    File.mkdir_p!(Path.dirname(dest_dir))

    with :ok <- download(url, tmp_file, opts),
         :ok <- extract(tmp_file, dest_dir),
         :ok <- validate_otp_dir(dest_dir, name) do
      File.rm(tmp_file)
      DalaDev.Output.success("  Cached at #{dest_dir}")
      {:ok, dest_dir}
    else
      error ->
        File.rm(tmp_file)
        File.rm_rf(dest_dir)
        error
    end
  end

  defp download(url, dest, opts) do
    # 5 minutes for large downloads
    timeout_ms = 300_000
    exec = Keyword.get(opts, :exec)

    result =
      if is_function(exec, 3) do
        exec.("curl", ["-L", "--fail", "--progress-bar", "-o", dest, url],
          stderr_to_stdout: true,
          timeout: timeout_ms
        )
      else
        DalaDev.Cmd.exec(
          "curl",
          ["-L", "--fail", "--progress-bar", "-o", dest, url],
          stderr_to_stdout: true,
          timeout: timeout_ms
        )
      end

    case result do
      {:ok, {_, 0}} ->
        :ok

      {:ok, {out, rc}} ->
        DalaDev.Error.new("curl failed (exit #{rc}): #{String.trim(out)}")

      {:error, :timeout} ->
        DalaDev.Error.new("curl timed out after #{div(timeout_ms, 1000)}s downloading #{url}")

      {:error, reason} ->
        DalaDev.Error.new("curl failed: #{inspect(reason)}")
    end
  end

  defp extract(tarball, dest_dir) do
    File.mkdir_p!(dest_dir)

    if String.ends_with?(tarball, ".tar.lz") do
      extract_tar_lz(tarball, dest_dir)
    else
      {cmd, args} = extract_command(tarball, dest_dir)

      case System.cmd(cmd, args, stderr_to_stdout: true) do
        {_, 0} -> :ok
        {out, rc} -> {:error, "#{cmd} extract failed (exit #{rc}): #{String.trim(out)}"}
      end
    end
  end

  defp extract_tar_lz(tarball, dest_dir) do
    tmp_dir = dest_dir <> ".extract_tmp_#{System.unique_integer([:positive])}"
    File.rm_rf(tmp_dir)
    File.mkdir_p!(tmp_dir)

    try do
      case System.cmd("tarlz", ["-xf", tarball, "-C", tmp_dir], stderr_to_stdout: true) do
        {_, 0} -> strip_single_top_level(tmp_dir, dest_dir)
        {out, rc} -> {:error, "tarlz extract failed (exit #{rc}): #{String.trim(out)}"}
      end
    rescue
      e in ErlangError ->
        {:error,
         "tarlz extract failed: #{Exception.message(e)}. Ensure `tarlz` (lzip) is installed."}
    after
      File.rm_rf(tmp_dir)
    end
  end

  defp strip_single_top_level(extracted_dir, dest_dir) do
    case File.ls(extracted_dir) do
      {:ok, [single]} ->
        src = Path.join(extracted_dir, single)

        case File.stat(src) do
          {:ok, %File.Stat{type: :directory}} ->
            move_dir_contents(src, dest_dir)

          {:ok, _} ->
            {:error,
             "OTP tarball extraction produced a single top-level file #{inspect(single)}; expected a directory wrapper"}

          {:error, reason} ->
            {:error,
             "failed to stat extracted OTP tarball entry #{inspect(single)}: #{inspect(reason)}"}
        end

      {:ok, []} ->
        {:error, "OTP tarball extraction produced no files"}

      {:ok, entries} ->
        {:error,
         "OTP tarball extraction produced unexpected top-level layout (expected 1 directory, got #{length(entries)} entries: #{Enum.join(Enum.sort(entries), ", ")})"}

      {:error, reason} ->
        {:error, "failed to read extracted OTP tarball contents: #{inspect(reason)}"}
    end
  end

  defp move_dir_contents(src_dir, dest_dir) do
    with {:ok, entries} <- File.ls(src_dir) do
      Enum.reduce_while(entries, :ok, fn entry, :ok ->
        src = Path.join(src_dir, entry)
        dst = Path.join(dest_dir, entry)

        case File.rename(src, dst) do
          :ok ->
            {:cont, :ok}

          {:error, _rename_reason} ->
            # Fallback for cross-device moves.
            case File.cp_r(src, dst) do
              {:ok, _} ->
                File.rm_rf(src)
                {:cont, :ok}

              {:error, reason, file} ->
                {:halt,
                 {:error,
                  "failed to move extracted OTP runtime entry #{file}: #{inspect(reason)}"}}
            end
        end
      end)
    else
      {:error, reason} ->
        {:error, "failed to list extracted OTP runtime directory: #{inspect(reason)}"}
    end
  end

  defp extract_command(tarball, dest_dir) do
    cond do
      String.ends_with?(tarball, ".tar.gz") or String.ends_with?(tarball, ".tgz") ->
        {"tar", ["xzf", tarball, "-C", dest_dir, "--strip-components=1"]}

      true ->
        {"tar", ["xf", tarball, "-C", dest_dir, "--strip-components=1"]}
    end
  end

  defp verify_erts(dir) do
    case Path.wildcard(Path.join(dir, "erts-*")) do
      [_ | _] ->
        :ok

      [] ->
        DalaDev.Error.new(
          "OTP extraction produced no erts-* directory in #{dir}.\\n" <>
            "       The tarball may have an unexpected layout.\\n" <>
            "       Run `mix dala.doctor` for diagnosis, or report at https://github.com/ohhi-vn/dala/issues"
        )
    end
  end

  # ── Local build fallback ─────────────────────────────────────────────────────

  defp local_fallback_enabled?(opts) do
    case Keyword.get(opts, :local_build_fallback) do
      value when is_boolean(value) ->
        value

      nil ->
        case System.get_env(@fallback_env) do
          nil -> true
          "" -> true
          value -> String.downcase(value) not in ["0", "false", "no", "off"]
        end

      value when is_binary(value) ->
        String.downcase(value) not in ["0", "false", "no", "off"]
    end
  end

  defp local_provision(name, tarball, dest_dir, _download_reason, opts) do
    DalaDev.Output.warn("  Download failed; attempting local OTP build fallback for #{name}...")

    with {:ok, source} <- find_or_build_local_tarball(name, tarball, opts) do
      extract_local_tarball(source, dest_dir, name)
    else
      {:error, reason} -> {:error, reason}
    end
    |> case do
      {:ok, _} = ok -> ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp extract_local_tarball(tarball_path, dest_dir, name) do
    File.mkdir_p!(Path.dirname(dest_dir))
    File.rm_rf(dest_dir)
    File.mkdir_p!(dest_dir)

    case extract(tarball_path, dest_dir) do
      :ok ->
        validation =
          if is_binary(name) do
            validate_otp_dir(dest_dir, name)
          else
            verify_erts(dest_dir)
          end

        case validation do
          :ok ->
            DalaDev.Output.success("  Cached local OTP runtime at #{dest_dir}")
            {:ok, dest_dir}

          {:error, reason} ->
            File.rm_rf(dest_dir)

            if is_binary(name) do
              {:error,
               "OTP runtime is not valid for #{name} in #{dest_dir}: #{format_reason(reason)}"}
            else
              {:error, reason}
            end
        end

      {:error, _} = err ->
        File.rm_rf(dest_dir)
        err
    end
  end

  defp format_combined_error(download_reason, fallback_reason) do
    download = format_reason(download_reason)
    fallback = format_reason(fallback_reason)

    """
    #{download}

    Local OTP build fallback also failed:
    #{fallback}
    """
    |> String.trim()
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason), do: inspect(reason)

  defp find_or_build_local_tarball(name, tarball, opts) do
    case find_local_tarball(tarball, opts) do
      {:ok, path} ->
        DalaDev.Output.info("  Using local OTP tarball: #{path}")
        {:ok, path}

      :not_found ->
        build_local_tarball(name, tarball, opts)

      {:error, _} = err ->
        err
    end
  end

  defp find_local_tarball(tarball, opts) do
    explicit_tarball =
      Keyword.get(opts, :local_tarball) ||
        Keyword.get(opts, :tarball) ||
        Keyword.get(opts, :local_tarball_path)

    cond do
      is_binary(explicit_tarball) and explicit_tarball != "" ->
        if File.regular?(explicit_tarball) do
          {:ok, explicit_tarball}
        else
          {:error, "explicit OTP tarball not found: #{explicit_tarball}"}
        end

      true ->
        dirs =
          [
            Keyword.get(opts, :local_tarball_dir),
            System.get_env("DALA_OTP_LOCAL_TARBALL_DIR"),
            System.get_env("DALA_OTP_LOCAL_OUT_DIR"),
            "/tmp",
            cache_base_dir()
          ]
          |> Enum.filter(&(is_binary(&1) and &1 != ""))
          |> Enum.uniq()

        Enum.find_value(dirs, :not_found, fn dir ->
          path = Path.join(dir, tarball)
          if File.regular?(path), do: {:ok, path}, else: nil
        end)
    end
  end

  defp cache_base_dir do
    System.get_env("DALA_CACHE_DIR") ||
      Path.join([System.get_env("HOME"), ".dala", "cache"])
  end

  defp build_local_tarball(name, tarball, opts) do
    case local_build_plan(name, tarball, opts) do
      {:ok, plan} -> run_local_build_plan(plan, opts)
      {:error, _} = err -> err
    end
  end

  defp local_build_plan(name, tarball, opts) do
    scripts_dir = resolve_scripts_dir(opts)

    otp_source =
      Keyword.get(opts, :otp_source) || System.get_env("DALA_OTP_SOURCE") ||
        Path.expand("~/code/otp")

    out_dir =
      Keyword.get(opts, :local_out_dir) || System.get_env("DALA_OTP_LOCAL_OUT_DIR") || "/tmp"

    with {:ok, scripts_dir} <- scripts_dir,
         :ok <- ensure_local_source(otp_source),
         {:ok, steps} <- local_build_steps(name, scripts_dir, otp_source, out_dir, opts) do
      {:ok,
       %{
         name: name,
         tarball: tarball,
         otp_source: otp_source,
         out_dir: out_dir,
         scripts_dir: scripts_dir,
         steps: steps,
         output_tarball: Path.join(out_dir, tarball)
       }}
    end
  end

  @doc false
  def resolve_scripts_dir(opts \\ []) do
    cond do
      is_binary(Keyword.get(opts, :scripts_dir)) ->
        dir = Keyword.get(opts, :scripts_dir)

        if File.dir?(dir),
          do: {:ok, dir},
          else: {:error, "local OTP build scripts dir not found: #{dir}"}

      true ->
        candidates = scripts_dir_candidates(opts)

        case Enum.find(candidates, &File.dir?/1) do
          nil -> {:error, missing_scripts_message(candidates)}
          dir -> {:ok, dir}
        end
    end
  end

  @doc false
  def scripts_dir_candidates(opts \\ []) do
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    app_dir = Keyword.get(opts, :app_dir, Application.app_dir(:dala_dev))
    deps_paths = Keyword.get_lazy(opts, :deps_paths, fn -> mix_deps_paths() end)
    dala_dep_path = Keyword.get(opts, :dala_dep_path, Map.get(deps_paths || %{}, :dala_dev))

    [
      Path.join(app_dir, "scripts/release"),
      Path.join(cwd, "scripts/release"),
      (is_binary(dala_dep_path) && Path.join(dala_dep_path, "scripts/release")) || nil,
      Path.join(cwd, "deps/dala_dev/scripts/release")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp mix_deps_paths do
    if Code.ensure_loaded?(Mix.Project) and function_exported?(Mix.Project, :deps_paths, 0) do
      try do
        Mix.Project.deps_paths()
      rescue
        _ -> %{}
      end
    else
      %{}
    end
  end

  defp missing_scripts_message(candidates) when is_list(candidates) do
    searched =
      candidates
      |> Enum.map_join("\n  - ", & &1)

    "local OTP build scripts not found. Searched:\n  - #{searched}\n" <>
      "Provide --scripts-dir PATH (or scripts_dir option), " <>
      "set DALA_OTP_LOCAL_TARBALL_DIR to a directory containing a prebuilt tarball, " <>
      "or run from a dala_dev source/dependency checkout that includes scripts/release."
  end

  defp missing_scripts_message(dir) when is_binary(dir) do
    missing_scripts_message([dir])
  end

  defp ensure_local_source(otp_source) do
    if File.dir?(otp_source) do
      :ok
    else
      {:error,
       "local OTP source not found at #{otp_source}. " <>
         "Set DALA_OTP_SOURCE to your OTP checkout (default ~/code/otp), " <>
         "or place #{otp_source |> Path.basename()} tarball in DALA_OTP_LOCAL_TARBALL_DIR. " <>
         "You can also disable fallback with #{@fallback_env}=0."}
    end
  end

  defp local_build_steps(name, _scripts_dir, otp_source, out_dir, opts) do
    base_env = %{"OTP_SRC" => otp_source, "OUT_DIR" => out_dir, "HASH" => @otp_hash}

    case name do
      @android_name ->
        release_dir = Keyword.get(opts, :android_release_dir, default_android_release_dir())
        xcompile_env = Map.merge(base_env, %{"RELEASE_ROOT" => release_dir})
        tar_env = Map.merge(base_env, %{"OTP_RELEASE" => release_dir})

        {:ok,
         [
           %{
             script: "xcompile_android.sh",
             env: xcompile_env,
             preflight: {:otp_source, otp_source}
           },
           %{script: "tarball_android_arm64.sh", env: tar_env, preflight: :after_previous_step}
         ]}

      @android_arm32_name ->
        release_dir =
          Keyword.get(opts, :android_arm32_release_dir, default_android_arm32_release_dir())

        xcompile_env = Map.merge(base_env, %{"RELEASE_ROOT" => release_dir})
        tar_env = Map.merge(base_env, %{"OTP_RELEASE" => release_dir})

        {:ok,
         [
           %{
             script: "xcompile_android_arm32.sh",
             env: xcompile_env,
             preflight: {:otp_source, otp_source}
           },
           %{script: "tarball_android_arm32.sh", env: tar_env, preflight: :after_previous_step}
         ]}

      @ios_sim_name ->
        release_dir = Keyword.get(opts, :ios_sim_release_dir, default_ios_sim_release_dir())
        xcompile_env = Map.merge(base_env, %{"RELEASE_ROOT" => release_dir})
        tar_env = Map.merge(base_env, %{"OTP_RELEASE" => release_dir})

        {:ok,
         [
           %{
             script: "xcompile_ios_sim.sh",
             env: xcompile_env,
             preflight: {:otp_source, otp_source}
           },
           %{script: "tarball_ios_sim.sh", env: tar_env, preflight: :after_previous_step}
         ]}

      @ios_device_name ->
        release_dir = Keyword.get(opts, :ios_device_release_dir, default_ios_device_release_dir())
        xcompile_env = Map.merge(base_env, %{"RELEASE_ROOT" => release_dir})
        tar_env = Map.merge(base_env, %{"OTP_RELEASE" => release_dir})

        {:ok,
         [
           %{
             script: "xcompile_ios_device.sh",
             env: xcompile_env,
             preflight: {:otp_source, otp_source}
           },
           %{script: "tarball_ios_device.sh", env: tar_env, preflight: :after_previous_step}
         ]}

      _ ->
        {:error, "no local build mapping for OTP runtime #{name}"}
    end
  end

  defp default_android_release_dir, do: "/tmp/otp-android"
  defp default_android_arm32_release_dir, do: "/tmp/otp-android-arm32"
  defp default_ios_sim_release_dir, do: "/tmp/otp-ios-sim"
  defp default_ios_device_release_dir, do: "/tmp/otp-ios-device"

  defp run_local_build_plan(plan, opts) do
    Enum.reduce_while(plan.steps, :ok, fn step, :ok ->
      script_path = Path.join(plan.scripts_dir, step.script)

      with :ok <- check_preflight(step.preflight, step.script),
           :ok <- run_script(script_path, step, plan, opts) do
        {:cont, :ok}
      else
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      :ok ->
        tarball = plan.output_tarball

        if File.regular?(tarball) do
          {:ok, tarball}
        else
          {:error,
           "local OTP build completed but tarball was not found at #{tarball}. " <>
             "Check scripts/release output and OUT_DIR."}
        end

      {:error, _} = err ->
        err
    end
  end

  defp check_preflight(:after_previous_step, _script), do: :ok

  defp check_preflight({:dir, dir}, script) do
    if File.dir?(dir) do
      :ok
    else
      {:error,
       "missing prerequisite directory #{dir} for #{script}. " <>
         "Build the OTP runtime install dir first (see build_release.md/scripts/release/README.md), " <>
         "or provide a local tarball via DALA_OTP_LOCAL_TARBALL_DIR."}
    end
  end

  defp check_preflight({:otp_source, otp_source}, script),
    do: check_preflight({:ios_device_source, otp_source}, script)

  defp check_preflight({:ios_device_source, otp_source}, _script) do
    cond do
      not File.dir?(otp_source) ->
        {:error, "missing OTP source at #{otp_source} (set DALA_OTP_SOURCE)"}

      not File.exists?(Path.join(otp_source, "otp_build")) ->
        {:error,
         "OTP source at #{otp_source} does not look like an OTP checkout (missing otp_build)"}

      true ->
        :ok
    end
  end

  defp run_script(script_path, step, plan, opts) do
    if not File.exists?(script_path) do
      {:error, "local build script not found: #{script_path}"}
    else
      DalaDev.Output.info("  Running local OTP build script: #{step.script}")

      env =
        step.env
        |> Enum.map(fn {k, v} -> {to_string(k), to_string(v)} end)

      cmd_opts = [
        stderr_to_stdout: true,
        env: env,
        timeout: Keyword.get(opts, :script_timeout, :infinity)
      ]

      exec = Keyword.get(opts, :exec)

      result =
        if is_function(exec, 3) do
          exec.("bash", [script_path], cmd_opts)
        else
          DalaDev.Cmd.exec("bash", [script_path], cmd_opts)
        end

      case result do
        {:ok, {_, 0}} ->
          :ok

        {:ok, {out, rc}} ->
          {:error,
           "local build script #{step.script} failed (exit #{rc}) for #{plan.name}:\n#{tail_text(out)}"}

        {:error, reason} ->
          {:error,
           "local build script #{step.script} failed for #{plan.name}: #{inspect(reason)}"}
      end
    end
  end

  defp tail_text(output) when is_binary(output) do
    output
    |> String.trim()
    |> String.split("\n")
    |> Enum.take(-20)
    |> Enum.join("\n")
  end

  defp tail_text(_), do: ""
end
