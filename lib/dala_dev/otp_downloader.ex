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

  @android_name "otp-android-#{@otp_hash}"
  @android_arm32_name "otp-android-arm32-#{@otp_hash}"
  @ios_sim_name "otp-ios-sim-#{@otp_hash}"
  @ios_device_name "otp-ios-device-#{@otp_hash}"

  @fallback_env "DALA_OTP_LOCAL_BUILD_FALLBACK"

  @doc """
  Ensures the Android OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.

  ## Parameters

  - `abi`: Android ABI (default: "arm64-v8a"). Use "armeabi-v7a" for 32-bit ARM.
  """
  @spec ensure_android(String.t(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_android(abi \\ "arm64-v8a", opts \\ []) do
    case abi do
      "armeabi-v7a" -> ensure(@android_arm32_name, "#{@android_arm32_name}.tar.gz", opts)
      _ -> ensure(@android_name, "#{@android_name}.tar.gz", opts)
    end
  end

  @doc """
  Ensures the iOS simulator OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.
  """
  @spec ensure_ios_sim(keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_ios_sim(opts \\ []) do
    ensure(@ios_sim_name, "#{@ios_sim_name}.tar.gz", opts)
  end

  @doc """
  Ensures the iOS device OTP release is cached.

  Returns `{:ok, path}` on success, `{:error, reason}` on failure.
  """
  @spec ensure_ios_device(keyword()) :: {:ok, String.t()} | {:error, term()}
  def ensure_ios_device(opts \\ []) do
    ensure(@ios_device_name, "#{@ios_device_name}.tar.gz", opts)
  end

  @doc "Returns the cached Android OTP directory path (may not exist yet)."
  @spec android_otp_dir(String.t()) :: String.t()
  def android_otp_dir(abi \\ "arm64-v8a") do
    case abi do
      "armeabi-v7a" -> cache_dir(@android_arm32_name)
      _ -> cache_dir(@android_name)
    end
  end

  @doc "Returns the cached iOS simulator OTP directory path (may not exist yet)."
  @spec ios_sim_otp_dir() :: String.t()
  def ios_sim_otp_dir, do: cache_dir(@ios_sim_name)

  @doc "Returns the cached iOS device OTP directory path (may not exist yet)."
  @spec ios_device_otp_dir() :: String.t()
  def ios_device_otp_dir, do: cache_dir(@ios_device_name)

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
              {:ok, _} = ok -> ok
              {:error, fallback_reason} -> {:error, format_combined_error(download_reason, fallback_reason)}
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
  @doc false
  @spec valid_otp_dir?(String.t(), String.t()) :: boolean()
  def valid_otp_dir?(dir, name) do
    base_valid? = File.dir?(dir) and Path.wildcard(Path.join(dir, "erts-*")) != []

    cond do
      not base_valid? -> false
      String.starts_with?(name, "otp-ios-device-") -> ios_device_extras_present?(dir)
      true -> true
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
         :ok <- verify_erts(dest_dir) do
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
    # The tarball extracts into a single top-level directory; strip it with --strip-components=1.
    case System.cmd("tar", ["xzf", tarball, "-C", dest_dir, "--strip-components=1"],
           stderr_to_stdout: true
         ) do
      {_, 0} -> :ok
      {out, rc} -> {:error, "tar failed (exit #{rc}): #{String.trim(out)}"}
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
      extract_local_tarball(source, dest_dir)
    else
      {:error, reason} -> {:error, reason}
    end
    |> case do
      {:ok, _} = ok -> ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp extract_local_tarball(tarball_path, dest_dir) do
    File.mkdir_p!(Path.dirname(dest_dir))
    File.rm_rf(dest_dir)
    File.mkdir_p!(dest_dir)

    case extract(tarball_path, dest_dir) do
      :ok ->
        case verify_erts(dest_dir) do
          :ok ->
            DalaDev.Output.success("  Cached local OTP runtime at #{dest_dir}")
            {:ok, dest_dir}

          {:error, _} = err ->
            File.rm_rf(dest_dir)
            err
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
    end
  end

  defp find_local_tarball(tarball, opts) do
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
    otp_source = Keyword.get(opts, :otp_source) || System.get_env("DALA_OTP_SOURCE") || Path.expand("~/code/otp")
    out_dir = Keyword.get(opts, :local_out_dir) || System.get_env("DALA_OTP_LOCAL_OUT_DIR") || "/tmp"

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

  defp resolve_scripts_dir(opts) do
    cond do
      is_binary(Keyword.get(opts, :scripts_dir)) ->
        dir = Keyword.get(opts, :scripts_dir)
        if File.dir?(dir), do: {:ok, dir}, else: {:error, "local OTP build scripts dir not found: #{dir}"}

      true ->
        app_dir = Application.app_dir(:dala_dev)
        dir = Path.join(app_dir, "scripts/release")

        if File.dir?(dir) do
          {:ok, dir}
        else
          # Dev/source checkout fallback
          cwd_dir = Path.join(File.cwd!(), "scripts/release")
          if File.dir?(cwd_dir), do: {:ok, cwd_dir}, else: {:error, missing_scripts_message(dir)}
        end
    end
  end

  defp missing_scripts_message(dir) do
    "local OTP build scripts not found (expected #{dir}). " <>
      "Set DALA_OTP_LOCAL_TARBALL_DIR to a directory containing the prebuilt tarball, " <>
      "or run the release scripts from a dala_dev source checkout."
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

        {:ok,
         [
           %{
             script: "tarball_android_arm64.sh",
             env: Map.put(base_env, "OTP_RELEASE", release_dir),
             preflight: {:dir, release_dir}
           }
         ]}

      @android_arm32_name ->
        release_dir = Keyword.get(opts, :android_arm32_release_dir, default_android_arm32_release_dir())

        {:ok,
         [
           %{
             script: "tarball_android_arm32.sh",
             env: Map.put(base_env, "OTP_RELEASE", release_dir),
             preflight: {:dir, release_dir}
           }
         ]}

      @ios_sim_name ->
        release_dir = Keyword.get(opts, :ios_sim_release_dir, default_ios_sim_release_dir())

        {:ok,
         [
           %{
             script: "tarball_ios_sim.sh",
             env: Map.put(base_env, "OTP_RELEASE", release_dir),
             preflight: {:dir, release_dir}
           }
         ]}

      @ios_device_name ->
        release_dir = Keyword.get(opts, :ios_device_release_dir, default_ios_device_release_dir())
        xcompile_env = Map.merge(base_env, %{"RELEASE_ROOT" => release_dir})
        tar_env = Map.merge(base_env, %{"OTP_RELEASE" => release_dir})

        steps =
          if ios_device_release_ready?(release_dir, otp_source) do
            [%{script: "tarball_ios_device.sh", env: tar_env, preflight: {:dir, release_dir}}]
          else
            [
              %{script: "xcompile_ios_device.sh", env: xcompile_env, preflight: {:ios_device_source, otp_source}},
              %{script: "tarball_ios_device.sh", env: tar_env, preflight: :after_previous_step}
            ]
          end

        {:ok, steps}

      _ ->
        {:error, "no local build mapping for OTP runtime #{name}"}
    end
  end

  defp default_android_release_dir, do: "/tmp/otp-android"
  defp default_android_arm32_release_dir, do: "/tmp/otp-android-arm32"
  defp default_ios_sim_release_dir, do: "/tmp/otp-ios-sim"
  defp default_ios_device_release_dir, do: "/tmp/otp-ios-device"

  defp ios_device_release_ready?(release_dir, otp_source) do
    File.dir?(release_dir) and File.exists?(Path.join(otp_source, "erts/aarch64-apple-ios/config.h"))
  end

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

  defp check_preflight({:ios_device_source, otp_source}, _script) do
    cond do
      not File.dir?(otp_source) ->
        {:error, "missing OTP source at #{otp_source} (set DALA_OTP_SOURCE)"}

      not File.exists?(Path.join(otp_source, "otp_build")) ->
        {:error, "OTP source at #{otp_source} does not look like an OTP checkout (missing otp_build)"}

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

      cmd_opts = [stderr_to_stdout: true, env: env, timeout: Keyword.get(opts, :script_timeout, :infinity)]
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
          {:error, "local build script #{step.script} failed for #{plan.name}: #{inspect(reason)}"}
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
