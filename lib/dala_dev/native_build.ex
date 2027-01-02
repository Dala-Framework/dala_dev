defmodule DalaDev.NativeBuild do
  @moduledoc """
  Builds native binaries (APK for Android, .app bundle for iOS simulator)
  for the current Dala project.

  Reads paths from `dala.exs` in the project root. If `dala.exs` is missing
  or paths haven't been configured, prints instructions and exits.

  OTP runtimes for Android and iOS are downloaded automatically from GitHub
  and cached at `~/.dala/cache/` by `DalaDev.OtpDownloader`.

  ## dala.exs keys

    * `:dala_dir`           — dala library repo (native C/ObjC/Swift source)
    * `:elixir_lib`        — Elixir stdlib lib dir
  """

  alias DalaDev.{Diagnostic, Evidence, Output}
  alias DalaDev.NativeBuild.{DeviceResult, FailureClassifier, Report, Result}

  @doc """
  Builds native binaries for all requested platforms and returns a structured report.

  Options:
    * `:platforms` - platforms to consider (`[:android, :ios]` default)
    * `:explicit_platforms` - platforms explicitly requested by the user; missing toolchain/scaffold becomes an error
    * `:device` - target device id
    * `:release` - build Android release bundle when true
    * `:all_devices` - build all available iOS targets
    * `:ios_profile_uuid` - physical iOS profile UUID override
    * `:project_dir` - project root (default `File.cwd!()`)
    * `:config` - preloaded config keyword (test seam)
    * `:exec` - command executor `(cmd, args, opts) -> {output, exit_code}` (test seam)
    * `:log_dir` - evidence log directory (test seam)
    * `:otp_downloader` - module implementing OTP ensure functions (test seam)
    * `:adb_available?` - boolean/function/override for adb availability
    * `:android_toolchain_available?` - boolean/function override
    * `:ios_toolchain_available?` - boolean/function override
    * `:discover_physical_ios` - function returning physical UDID or nil
    * `:sleep` - function used for device waits (test seam)
  """
  @spec build_all_report(keyword()) :: Report.t()
  def build_all_report(opts \\ []) do
    project_dir = Keyword.get(opts, :project_dir, File.cwd!())
    cfg = Keyword.get_lazy(opts, :config, fn -> DalaDev.Build.Config.load_config(project_dir) end)
    cfg = merge_build_opts(cfg, opts)

    platforms = Keyword.get(opts, :platforms, [:android, :ios])
    explicit_platforms = MapSet.new(Keyword.get(opts, :explicit_platforms, []))
    device_id = Keyword.get(opts, :device, nil)
    release = Keyword.get(opts, :release, false)
    all_devices? = Keyword.get(opts, :all_devices, false)
    platforms = narrow_platforms_for_device(platforms, device_id)

    ctx = %{
      opts: opts,
      project_dir: project_dir,
      cfg: cfg,
      device_id: device_id,
      install?: Keyword.get(opts, :install, true),
      explicit_platforms: explicit_platforms,
      exec: Keyword.get(opts, :exec),
      log_dir: Keyword.get(opts, :log_dir),
      otp: Keyword.get(opts, :otp_downloader, DalaDev.OtpDownloader),
      sleep: Keyword.get(opts, :sleep, &:timer.sleep/1)
    }

    android_results =
      if :android in platforms do
        [build_android_target(ctx, release, :android in explicit_platforms)]
      else
        []
      end

    ios_results =
      if :ios in platforms do
        build_ios_targets(ctx, all_devices?, :ios in explicit_platforms)
      else
        []
      end

    results = android_results ++ ios_results

    notices =
      cond do
        results == [] ->
          [
            Diagnostic.warn("build.targets.none", "No native build targets selected", %{
              detail:
                "No requested platform produced a build result (missing scaffold/toolchain or no platforms selected).",
              remediation: [
                "Run `mix dala.deploy --native --android` or `--ios` to request a platform explicitly.",
                "Run `mix dala.doctor --section Build` to check toolchains and project scaffolding."
              ]
            })
          ]

        Enum.all?(results, &(&1.status == :skipped)) ->
          [
            Diagnostic.warn("build.targets.skipped", "All native build targets were skipped", %{
              detail:
                Enum.map_join(results, "; ", fn r -> "#{r.platform}: #{r.diagnostic.summary}" end),
              remediation: ["Request a platform explicitly or install the missing toolchain."]
            })
          ]

        true ->
          []
      end

    report = Report.new(results, notices: notices)
    print_report(report)
    report
  end

  @doc """
  Builds native binaries for all platforms present in the project.
  Runs Android Gradle build if `android/` dir exists.
  Runs iOS build script if `ios/build.sh` exists (simulator), or
  `xcodebuild` if targeting a physical iOS device via `device:` opt.
  """
  @spec build_all(keyword()) :: boolean()
  def build_all(opts \\ []) do
    opts
    |> build_all_report()
    |> Report.ok?()
  end

  # ── Android ──────────────────────────────────────────────────────────────────

  defp build_android_target(ctx, release, explicit?) do
    project_dir = ctx.project_dir
    has_scaffold? = File.dir?(Path.join(project_dir, "android"))
    available? = android_toolchain_available?(ctx, project_dir)

    cond do
      not has_scaffold? and explicit? ->
        error_result(
          :android,
          android_target(release),
          :config,
          "build.android.missing_scaffold",
          "Android project scaffold was not found",
          detail: "Expected an `android/` directory in #{project_dir}.",
          remediation: ["Run `mix dala.install` to generate the Android project scaffold."]
        )

      not has_scaffold? ->
        skipped_result(
          :android,
          android_target(release),
          "build.android.skipped",
          "Android build skipped: android/ scaffold not found",
          remediation: ["Run `mix dala.install` to generate the Android project scaffold."]
        )

      not available? and explicit? ->
        android_toolchain_error(android_target(release), project_dir)

      not available? ->
        warn_skipped_android(project_dir)

        skipped_result(
          :android,
          android_target(release),
          "build.android.skipped",
          "Android build skipped: toolchain not available",
          detail: android_toolchain_detail(project_dir),
          remediation: android_toolchain_remediation(project_dir)
        )

      release ->
        build_android_release(ctx)

      true ->
        build_android(ctx)
    end
  end

  defp android_target(true), do: :release
  defp android_target(false), do: :debug

  defp build_android(%{cfg: cfg, device_id: device_id} = ctx) do
    Output.info("  Building Android APK (debug)...")
    bundle_id = cfg[:bundle_id] || DalaDev.Config.bundle_id()
    apk = Path.join(ctx.project_dir, "android/app/build/outputs/apk/debug/app-debug.apk")
    install? = Map.get(ctx, :install?, true)

    with {:ok, android_env} <- resolve_android_env(ctx),
         ctx <- Map.put(ctx, :android_env, android_env),
         {:ok, otp_dirs} <- ensure_android_otps(ctx, android_env.abis),
         ctx = Map.put(ctx, :android_otp_dirs, otp_dirs),
         :ok <- ensure_android_jni_libs(ctx, otp_dirs),
         :ok <- ensure_android_rust_libs(ctx, :debug),
         :ok <- ensure_launcher_icons(ctx, :debug),
         {:ok, gradle_diag} <- gradle_assemble(ctx) do
      if install? do
        with {:ok, install_devices} <-
               adb_install_all(apk, bundle_id, device_id, ctx),
             :ok <-
               maybe_push_otp_release_android(
                 ctx,
                 bundle_id,
                 cfg[:elixir_lib],
                 otp_dirs,
                 device_id,
                 install_devices
               ) do
          Result.new(
            :android,
            :debug,
            :ok,
            :complete,
            Diagnostic.ok("build.android.ok", "Android debug build completed",
              detail: "APK installed and OTP pushed where installation succeeded.",
              data: %{
                platform: "android",
                target: "debug",
                stage: "complete",
                artifact: apk,
                env: android_env.env,
                abis: android_env.abis
              }
            ),
            diagnostics: [gradle_diag],
            devices: install_devices
          )
        else
          {:error, %Result{} = result} -> result
          {:error, reason} -> build_error_result(:android, :debug, :install, reason)
        end
      else
        size =
          case File.stat(apk) do
            {:ok, %{size: size}} -> size
            _ -> nil
          end

        detail =
          if is_integer(size),
            do: "APK: #{apk} (#{format_size(size)})",
            else: "APK: #{apk}"

        Result.new(
          :android,
          :debug,
          :ok,
          :complete,
          Diagnostic.ok("build.android.artifact.ok", "Android debug APK built",
            detail: detail,
            data: %{
              platform: "android",
              target: "debug",
              stage: "complete",
              artifact: apk,
              bytes: size,
              env: android_env.env,
              abis: android_env.abis
            }
          ),
          diagnostics: [gradle_diag]
        )
      end
    else
      {:error, %Result{} = result} -> result
      {:error, reason} -> build_error_result(:android, :debug, :build, reason)
    end
  end

  defp build_android_release(%{cfg: _cfg} = ctx) do
    Output.info("  Building Android App Bundle (release)...")
    aab = Path.join(ctx.project_dir, "android/app/build/outputs/bundle/release/app-release.aab")

    with {:ok, android_env} <- resolve_android_env(ctx),
         ctx <- Map.put(ctx, :android_env, android_env),
         {:ok, otp_dirs} <- ensure_android_otps(ctx, android_env.abis),
         ctx = Map.put(ctx, :android_otp_dirs, otp_dirs),
         :ok <- ensure_android_jni_libs(ctx, otp_dirs),
         :ok <- ensure_android_rust_libs(ctx, :release),
         :ok <- ensure_launcher_icons(ctx, :release),
         {:ok, gradle_diag} <- gradle_bundle_release(ctx) do
      if File.exists?(aab) do
        size = File.stat!(aab).size
        Output.info("  AAB: #{aab}")
        Output.info("  Size: #{format_size(size)}")

        Result.new(
          :android,
          :release,
          :ok,
          :complete,
          Diagnostic.ok("build.android.release.ok", "Android release bundle completed",
            detail: "AAB: #{aab} (#{format_size(size)})",
            data: %{
              platform: "android",
              target: "release",
              stage: "complete",
              artifact: aab,
              bytes: size,
              env: android_env.env,
              abis: android_env.abis
            }
          ),
          diagnostics: [gradle_diag]
        )
      else
        error_result(
          :android,
          :release,
          :gradle,
          "build.android.release.missing_artifact",
          "Android release build finished but AAB was not found",
          detail: "Expected artifact at #{aab}.",
          remediation: ["Inspect the Gradle log and rerun `mix dala.release.android`."]
        )
      end
    else
      {:error, %Result{} = result} -> result
      {:error, reason} -> build_error_result(:android, :release, :build, reason)
    end
  end

  # ── Android install / OTP push ───────────────────────────────────────────────

  defp resolve_android_env(ctx) do
    case DalaDev.Build.Targets.resolve_native_env(
           platform: :android,
           target: ctx.opts[:target],
           device: ctx.device_id,
           android_devices: Keyword.get(ctx.opts, :android_devices, default_test_devices(ctx.opts)),
           host_arch: Keyword.get(ctx.opts, :host_arch)
         ) do
      {:ok, env} ->
        {:ok, env}

      {:error, reason} ->
        {:error,
         error_result(
           :android,
           android_target(Keyword.get(ctx.opts, :release, false)),
           :config,
           "build.android.target",
           "Invalid Android build target selection",
           detail: reason,
           remediation: [
             "Pass a valid --target (#{Enum.join(DalaDev.Build.Targets.native_envs(), ", ")}) and/or --device."
           ]
         )}
    end
  end

  defp ensure_android_otps(ctx, abis) do
    Enum.reduce_while(abis, {:ok, %{}}, fn abi, {:ok, acc} ->
      case ensure_otp(ctx, :android, abi) do
        {:ok, dir} -> {:cont, {:ok, Map.put(acc, abi, dir)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp ensure_android_jni_libs(ctx, otp_dirs) do
    Enum.reduce_while(otp_dirs, :ok, fn {abi, otp_dir}, :ok ->
      case ensure_jni_libs(otp_dir, abi, ctx.project_dir) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  @doc false
  def ensure_jni_libs(otp_dir, abi, project_dir) do
    jni_libs = Path.join([project_dir, "android", "app", "src", "main", "jniLibs", abi])
    File.mkdir_p!(jni_libs)

    erts_bins = Path.wildcard("#{otp_dir}/erts-*/bin") |> List.first()

    case android_erts_helper_copy_plan(erts_bins, otp_dir, abi) do
      {:error, reason} ->
        {:error, reason}

      {:ok, copies} ->
        Enum.each(copies, fn {src, dst_name} ->
          File.cp!(src, Path.join(jni_libs, dst_name))
        end)

        :ok
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp android_erts_helper_copy_plan(nil, otp_dir, abi) do
    {:error,
     "Android OTP runtime (#{abi}) has no erts-*/bin directory in #{otp_dir}. " <>
       "Re-provision with `mix dala.otp clear --target #{android_otp_target(abi)}` then " <>
       "`mix dala.otp build --target #{android_otp_target(abi)} --otp-source <otp>` (or import a fixed tarball)."}
  end

  defp android_erts_helper_copy_plan(erts_bins, otp_dir, abi) do
    helpers = [
      {"erl_child_setup", "liberl_child_setup.so"},
      {"inet_gethost", "libinet_gethost.so"},
      {"epmd", "libepmd.so"}
    ]

    missing =
      Enum.flat_map(helpers, fn {exe, _lib} ->
        src = Path.join(erts_bins, exe)
        if File.exists?(src), do: [], else: [exe]
      end)

    if missing != [] do
      {:error,
       "Android OTP runtime (#{abi}) is missing required ERTS helper executables (#{Enum.join(missing, ", ")}) in #{otp_dir}. " <>
         "Re-provision with `mix dala.otp clear --target #{android_otp_target(abi)}` then " <>
         "`mix dala.otp build --target #{android_otp_target(abi)} --otp-source <otp>` (or import a fixed tarball)."}
    else
      bad =
        Enum.flat_map(helpers, fn {exe, _lib} ->
          src = Path.join(erts_bins, exe)

          case DalaDev.AndroidElf.check_file(src) do
            {:ok, %{ok?: true}} ->
              []

            {:ok, check} ->
              [check]

            {:error, reason} ->
              [
                %{
                  path: src,
                  ok?: false,
                  aligns: [],
                  min_align: DalaDev.AndroidElf.min_align(),
                  error: reason
                }
              ]
          end
        end)

      if bad == [] do
        {:ok, Enum.map(helpers, fn {exe, lib} -> {Path.join(erts_bins, exe), lib} end)}
      else
        details = DalaDev.AndroidElf.misaligned_summary(bad)

        {:error,
         "Android OTP runtime (#{abi}) is not 16 KB ELF-aligned: #{details}. " <>
           "Android 15+/Google Play requires 16 KB page-size compatible native libraries. " <>
           "Re-provision with `mix dala.otp clear --target #{android_otp_target(abi)}` then " <>
           "`mix dala.otp build --target #{android_otp_target(abi)} --otp-source <otp>` (or import a fixed tarball), then retry."}
      end
    end
  end

  defp android_otp_target("armeabi-v7a"), do: "android-arm32"
  defp android_otp_target(_), do: "android-arm64"

  defp ensure_android_rust_libs(ctx, target) do
    dala_dir = ctx.cfg[:dala_dir]

    abis =
      (ctx[:android_env] && ctx.android_env.abis) ||
        Keyword.get(ctx.opts, :android_abis, DalaDev.NativeBuild.AndroidRust.required_abis())

    rust_opts =
      [
        exec: ctx.exec,
        log_dir: ctx.log_dir,
        project_dir: ctx.project_dir,
        abis: abis
      ]
      |> Keyword.merge(Keyword.take(ctx.opts, [:cargo, :rustup, :ndk_home, :sdk_dir]))

    result =
      case Keyword.get(ctx.opts, :android_rust_ensure) do
        fun when is_function(fun, 2) -> fun.(dala_dir, rust_opts)
        fun when is_function(fun, 1) -> fun.(dala_dir)
        _ -> DalaDev.NativeBuild.AndroidRust.ensure(dala_dir, rust_opts)
      end

    case result do
      :ok ->
        :ok

      {:error, issue} ->
        stage = if issue[:kind] == :rust_build_failed, do: :rust_build, else: :rust_preflight

        library =
          if is_binary(issue[:path]), do: Path.basename(issue[:path]), else: "libdala_beam.a"

        summary =
          if issue[:kind] == :rust_build_failed do
            issue[:message]
          else
            abi = if is_binary(issue[:abi]), do: " (#{issue[:abi]})", else: ""
            "Missing Dala Android Rust library #{library}#{abi}"
          end

        detail =
          cond do
            is_binary(issue[:detail]) and issue[:detail] != "" ->
              issue[:detail] <>
                if(is_binary(issue[:path]), do: "\nExpected artifact: #{issue[:path]}", else: "")

            is_binary(issue[:path]) ->
              "#{issue[:message]}\nExpected artifact: #{issue[:path]}"

            true ->
              issue[:message]
          end

        {:error,
         error_result(
           :android,
           target,
           stage,
           "build.android.rust_libs",
           summary,
           detail: detail,
           remediation: issue[:remediation] || [],
           log_path: issue[:log_path],
           data: %{
             cause: to_string(issue[:kind]),
             abi: issue[:abi],
             abis: abis,
             rust_target: issue[:target],
             path: issue[:path],
             excerpt: issue[:excerpt],
             command: issue[:command],
             exit_code: issue[:exit_code]
           }
         )}
    end
  end

  defp ensure_launcher_icons(ctx, target) do
    case DalaDev.IconGenerator.missing_launcher_icons(ctx.project_dir) do
      [] ->
        :ok

      missing ->
        references = Enum.join(missing, ", ")

        {:error,
         error_result(
           :android,
           target,
           :config,
           "build.android.launcher_icon",
           "Launcher icon resource missing: #{references}",
           detail:
             "AndroidManifest.xml references #{references}, but no matching file exists under android/app/src/main/res/.",
           remediation: [
             "Run `mix dala.icon` to generate launcher icons, or `mix dala.install` to regenerate placeholder icons.",
             "Rerun `mix dala.deploy --native` after the icons exist."
           ],
           data: %{missing: missing}
         )}
    end
  end

  defp gradle_assemble(ctx) do
    gradle_build(ctx, :debug)
  end

  defp gradle_bundle_release(ctx) do
    with :ok <- apply_release_signing_config(ctx) do
      gradle_build(ctx, :release)
    end
  end

  defp gradle_build(ctx, :debug) do
    Output.info("  Running Gradle assembleDebug...")
    Output.info("  (first build may take a few minutes while CMake compiles native code)")
    run_gradle(ctx, "assembleDebug")
  end

  defp gradle_build(ctx, :release) do
    Output.info("  Running Gradle bundleRelease...")
    Output.info("  (first build may take a few minutes while CMake compiles native code)")
    run_gradle(ctx, "bundleRelease")
  end

  defp run_gradle(ctx, task) do
    android_dir = Path.join(ctx.project_dir, "android")
    gradlew = Path.join(android_dir, "gradlew")

    if Keyword.get(ctx.opts, :clear_gradle_locks, is_nil(ctx.exec)),
      do: clear_stale_gradle_locks()

    cond do
      not File.exists?(gradlew) ->
        diag =
          Diagnostic.error("build.android.gradle", "Gradle wrapper not found",
            detail: "Expected gradlew at #{gradlew}.",
            remediation: [
              "Run `mix dala.install` to generate/regenerate the Android project.",
              "Rerun: (cd android && ./gradlew #{task})"
            ],
            data: %{platform: "android", stage: "gradle", task: task}
          )

        {:error, Result.new(:android, target_for_task(task), :error, :gradle, diag)}

      true ->
        # Use bash scriptpath to avoid inherited-pipe hangs (see prior note in codebase).
        cmd = "bash"
        args = [gradlew, task, "--no-daemon"]

        result =
          Evidence.run(cmd, args,
            cd: android_dir,
            stderr_to_stdout: true,
            exec: ctx.exec,
            log_dir: ctx.log_dir,
            stage: :gradle,
            label: "android-gradle-#{task}",
            env: gradle_env(ctx)
          )

        maybe_print_output(result, ctx.opts)

        if result.ok do
          {:ok,
           Evidence.diagnostic(result, "build.android.gradle", "Gradle #{task} completed",
             severity: :ok,
             data: %{platform: "android", stage: "gradle", task: task}
           )}
        else
          classified =
            FailureClassifier.classify(:android, :gradle, result, %{
              task: task,
              label: "Gradle #{task}",
              rerun: "(cd android && ./gradlew #{task})"
            })

          diag =
            Diagnostic.error("build.android.gradle", classified.summary,
              detail: classified.detail,
              remediation: classified.remediation,
              log_path: result.log_path,
              data:
                Map.merge(
                  %{
                    platform: "android",
                    stage: "gradle",
                    task: task,
                    command: result.display,
                    exit_code: result.exit_code,
                    excerpt: result.excerpt
                  },
                  classified.data
                )
            )

          {:error,
           Result.new(:android, target_for_task(task), :error, :gradle, diag,
             log_path: result.log_path
           )}
        end
    end
  end

  defp target_for_task("bundleRelease"), do: :release
  defp target_for_task(_), do: :debug

  defp gradle_env(ctx) do
    env =
      case ctx[:android_env] do
        %{env: env_name, abis: abis} ->
          [{"DALA_BUILD_ENV", env_name}, {"DALA_ANDROID_ABIS", Enum.join(abis, ",")}]

        _ ->
          []
      end

    otp_dirs = Map.get(ctx, :android_otp_dirs, %{})

    Enum.reduce(Enum.sort_by(otp_dirs, fn {abi, _} -> abi end), env, fn {abi, dir}, acc ->
      key = "DALA_ANDROID_OTP_" <> (abi |> String.upcase() |> String.replace(~r/[^A-Z0-9]/, "_"))
      acc ++ [{key, dir}]
    end)
  end

  defp apply_release_signing_config(ctx) do
    cfg = ctx.cfg
    signing = cfg[:android_signing]

    cond do
      not is_list(signing) ->
        Output.warn(
          "  Warning: No android_signing config in dala.exs. Release build will use debug signing."
        )

        Output.info("  Add to dala.exs:")
        Output.info("")
        Output.info("    config :dala_dev,")
        Output.info("      android_signing: [")
        Output.info("        store_file: \"~/.android/keystore.jks\",")
        Output.info("        store_password: \"your_password\",")
        Output.info("        key_alias: \"your_alias\",")
        Output.info("        key_password: \"your_password\"")
        Output.info("      ]")
        :ok

      true ->
        store_file = signing[:store_file] |> to_string() |> Path.expand()
        store_password = signing[:store_password]
        key_alias = signing[:key_alias]
        key_password = signing[:key_password]

        unless File.exists?(store_file) do
          Output.warn("Warning: Keystore not found at #{store_file}")
        end

        props_path = Path.join([ctx.project_dir, "android", "gradle.properties"])
        props = if File.exists?(props_path), do: File.read!(props_path), else: ""

        signing_block = """
        # Android release signing (added by dala)
        android.injected.signing.store.file=#{store_file}
        android.injected.signing.store.password=#{store_password}
        android.injected.signing.key.alias=#{key_alias}
        android.injected.signing.key.password=#{key_password}
        """

        props =
          props
          |> String.split("\n")
          |> Enum.reject(&String.contains?(&1, "android.injected.signing"))
          |> Enum.join("\n")

        File.write!(props_path, props <> signing_block)
        :ok
    end
  rescue
    e -> {:error, "Failed to configure Android release signing: #{Exception.message(e)}"}
  end

  # Remove stale Gradle lock files left behind when a build is interrupted.
  defp clear_stale_gradle_locks do
    gradle_home =
      System.get_env("GRADLE_USER_HOME") ||
        Path.join(System.user_home!(), ".gradle")

    patterns = [
      "#{gradle_home}/daemon/*/registry.bin.lock",
      "#{gradle_home}/wrapper/dists/**/*.lck",
      "#{gradle_home}/native/**/*.lock",
      "#{gradle_home}/caches/**/*.lock",
      "#{gradle_home}/caches/**/*.lck"
    ]

    Enum.each(patterns, fn pattern ->
      Path.wildcard(pattern, match_dot: true) |> Enum.each(&File.rm/1)
    end)
  end

  defp adb_install_all(apk, bundle_id, device_id, ctx) do
    case run_shell_cmd("adb", ["devices"], ctx) do
      {output, 0} ->
        serials =
          output
          |> parse_adb_serials()
          |> filter_serials(device_id)

        if serials == [] do
          {:error,
           error_result(
             :android,
             :debug,
             :install,
             "build.android.install.no_devices",
             "No Android devices available for APK install",
             detail:
               if(device_id,
                 do: "No connected adb device matched #{device_id}.",
                 else: "No connected adb devices were reported by `adb devices`."
               ),
             remediation: [
               "Connect a device or start an emulator, then rerun the build.",
               "Run `mix dala.devices` to confirm device visibility."
             ]
           )}
        else
          devices =
            Enum.map(serials, fn serial ->
              install_apk_to_device(serial, apk, bundle_id, ctx)
            end)

          failed = Enum.filter(devices, &(&1.status == :error))
          ok = Enum.filter(devices, &(&1.status == :ok))

          cond do
            ok == [] ->
              first = hd(failed)

              {:error,
               Result.new(:android, :debug, :error, :install, first.diagnostic,
                 diagnostics: Enum.map(failed, & &1.diagnostic),
                 devices: devices,
                 log_path: first.log_path
               )}

            failed != [] ->
              summary =
                "APK install failed on #{length(failed)} device(s); OTP push skipped for failed devices"

              diag =
                Diagnostic.error("build.android.install.partial", summary,
                  detail:
                    Enum.map_join(failed, "; ", fn d -> "#{d.serial}: #{d.diagnostic.summary}" end),
                  remediation: [
                    "Fix the device install issue and rerun `mix dala.deploy --native --android`.",
                    "Run `adb devices -l` and confirm the target device is authorized."
                  ],
                  data: %{
                    platform: "android",
                    stage: "install",
                    failed: Enum.map(failed, & &1.serial)
                  }
                )

              {:error,
               Result.new(:android, :debug, :error, :install, diag,
                 diagnostics: [diag | Enum.map(failed, & &1.diagnostic)],
                 devices: devices,
                 log_path: first_log_path(failed)
               )}

            true ->
              {:ok, devices}
          end
        end

      {out, _} ->
        {:error,
         error_result(
           :android,
           :debug,
           :install,
           "build.android.install.adb_devices",
           "Failed to list Android devices via adb",
           detail: String.trim(out),
           remediation: [
             "Ensure `adb` is installed and on PATH.",
             "Run `adb devices` manually to inspect the failure."
           ]
         )}
    end
  end

  defp install_apk_to_device(serial, apk, bundle_id, ctx) do
    Output.info("  Installing APK on #{serial}...")

    _ = run_shell_cmd("adb", ["-s", serial, "shell", "am", "force-stop", bundle_id], ctx)
    _ = run_shell_cmd("adb", ["-s", serial, "uninstall", bundle_id], ctx)

    {install_out, install_rc} = run_shell_cmd("adb", ["-s", serial, "install", apk], ctx)
    output = install_out || ""

    if install_rc != 0 or String.contains?(output, "INSTALL_FAILED") do
      reason_line =
        output
        |> String.split("\n")
        |> Enum.find(&String.contains?(&1, "INSTALL_FAILED"))
        |> Kernel.||(String.trim(output))

      detail =
        if is_binary(reason_line) and reason_line != "",
          do: String.trim(reason_line),
          else: "adb install exited #{install_rc}"

      classified =
        FailureClassifier.classify(
          :android,
          :install,
          %Evidence.Result{
            command: "adb",
            args: ["-s", serial, "install", apk],
            display: "adb -s #{serial} install #{apk}",
            exit_code: install_rc,
            ok: false,
            output: output,
            excerpt: Evidence.bounded_tail(output),
            log_path: nil,
            error: :exit_status,
            duration_ms: 0,
            stage: :install
          },
          %{label: "APK install", device: serial, rerun: "adb -s #{serial} install #{apk}"}
        )

      diag =
        Diagnostic.error("build.android.install", "APK install failed on #{serial}",
          detail: detail,
          remediation: classified.remediation,
          data: %{
            platform: "android",
            stage: "install",
            device: serial,
            exit_code: install_rc,
            excerpt: Evidence.bounded_tail(output)
          }
        )

      Output.warn("  ⚠  #{serial}: APK install failed — #{detail}")
      Output.info("     (OTP push will be skipped for this device)")
      DeviceResult.new(serial, :error, diag, stage: :install)
    else
      fix_erts_helper_labels(serial, bundle_id, ctx)

      DeviceResult.new(
        serial,
        :ok,
        Diagnostic.ok("build.android.install", "APK installed on #{serial}",
          data: %{platform: "android", stage: "install", device: serial}
        ),
        stage: :install
      )
    end
  end

  # Android 15 streaming install labels ERTS helper .so files as app_data_file
  # instead of apk_data_file, blocking execute_no_trans by untrusted_app.
  # Fix by chcon-ing them back to apk_data_file (requires root / emulator).
  defp fix_erts_helper_labels(serial, bundle_id, ctx) do
    adb = fn args -> run_shell_cmd("adb", ["-s", serial | args], ctx) end

    rooted? =
      case adb.(["root"]) do
        {out, 0} ->
          String.contains?(out, "restarting") or String.contains?(out, "already running as root")

        _ ->
          false
      end

    if rooted? do
      sleep(ctx, 800)

      {lib_dir_out, _} =
        adb.([
          "shell",
          "pm dump #{bundle_id} | grep nativeLibraryDir | head -1 | awk '{print $NF}'"
        ])

      lib_dir = String.trim(lib_dir_out)

      if lib_dir != "" do
        for lib <- ["liberl_child_setup.so", "libinet_gethost.so", "libepmd.so"] do
          adb.(["shell", "chcon", "u:object_r:apk_data_file:s0", "#{lib_dir}/#{lib}"])
        end
      end
    end
  end

  defp maybe_push_otp_release_android(
         ctx,
         bundle_id,
         elixir_lib,
         otp_dirs,
         _device_id,
         install_devices
       ) do
    ok_serials = install_devices |> Enum.filter(&(&1.status == :ok)) |> Enum.map(& &1.serial)

    if ok_serials == [] do
      {:error,
       error_result(
         :android,
         :debug,
         :otp_push,
         "build.android.otp_push.no_successful_installs",
         "OTP push skipped because no APK install succeeded",
         remediation: ["Fix APK installation failures first, then rerun the build."]
       )}
    else
      # Only push to devices that installed successfully.
      push_otp_release_android(ctx, bundle_id, elixir_lib, otp_dirs, ok_serials)
    end
  end

  defp push_otp_release_android(ctx, bundle_id, elixir_lib, otp_dirs, target_serials) do
    app_data = "/data/data/#{bundle_id}/files"

    Output.info("  Pushing OTP release to device(s)...")

    serials =
      case target_serials do
        list when is_list(list) -> list
        _ -> []
      end

    if serials == [], do: Output.info("  (no devices to push OTP to)")

    Enum.reduce_while(serials, :ok, fn serial, _ ->
      case device_otp_dir(serial, otp_dirs, ctx) do
        {:ok, otp_dir} ->
          result =
            try do
              push_otp_to_device(ctx, serial, bundle_id, app_data, otp_dir, elixir_lib)
            catch
              {:skip, _} -> :ok
            end

          case result do
            :ok -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, reason}}
          end

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  defp device_otp_dir(serial, otp_dirs, ctx) when is_map(otp_dirs) do
    {abi_out, _} =
      run_shell_cmd("adb", ["-s", serial, "shell", "getprop", "ro.product.cpu.abi"], ctx)

    abi = String.trim(abi_out)
    otp_dir_for_abi(abi, otp_dirs)
  end

  @doc "Returns the OTP directory for the given Android ABI string."
  @spec otp_dir_for_abi(String.t(), String.t() | map(), String.t() | nil) ::
          String.t() | {:ok, String.t()} | {:error, String.t()}
  def otp_dir_for_abi(abi, %{} = otp_dirs, _legacy) do
    otp_dir_for_abi(abi, otp_dirs)
  end

  def otp_dir_for_abi("armeabi-v7a", _arm64, arm32), do: arm32
  def otp_dir_for_abi(_abi, arm64, _arm32), do: arm64

  @doc false
  @spec otp_dir_for_abi(String.t(), map()) :: {:ok, String.t()} | {:error, String.t()}
  def otp_dir_for_abi(abi, otp_dirs) when is_map(otp_dirs) do
    cond do
      is_binary(Map.get(otp_dirs, abi)) ->
        {:ok, Map.get(otp_dirs, abi)}

      abi == "" and map_size(otp_dirs) == 1 ->
        {:ok, otp_dirs |> Map.values() |> hd()}

      true ->
        selected = otp_dirs |> Map.keys() |> Enum.sort() |> Enum.join(", ")

        {:error,
         "No OTP runtime was provisioned for device ABI #{inspect(abi)}. Selected ABIs: #{selected}"}
    end
  end

  defp push_otp_to_device(ctx, serial, bundle_id, app_data, otp_dir, elixir_lib) do
    adb = fn args -> run_shell_cmd("adb", ["-s", serial | args], ctx) end

    {pm_out, _} = adb.(["shell", "pm", "list", "packages", bundle_id])

    unless String.contains?(pm_out, "package:#{bundle_id}") do
      Output.warn("  ⚠  #{serial}: #{bundle_id} not installed — skipping OTP push")
      throw({:skip, serial})
    end

    adb.(["shell", "am", "start", "-n", "#{bundle_id}/.MainActivity"])
    sleep(ctx, 2000)
    adb.(["shell", "am", "force-stop", bundle_id])
    sleep(ctx, 500)

    case adb.(["root"]) do
      {out, 0} ->
        if String.contains?(out, "restarting") or String.contains?(out, "already running as root") do
          sleep(ctx, 1000)
          push_otp_root(adb, app_data, otp_dir, elixir_lib)
        else
          push_otp_runas(ctx, serial, bundle_id, app_data, otp_dir, elixir_lib)
        end

      _ ->
        push_otp_runas(ctx, serial, bundle_id, app_data, otp_dir, elixir_lib)
    end
  end

  defp push_otp_root(adb, app_data, otp_dir, elixir_lib) do
    try do
      adb.(["shell", "mkdir -p #{app_data}/otp"])

      case adb.(["push", "#{otp_dir}/.", "#{app_data}/otp/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push OTP release failed: #{String.slice(out, -300, 300)}"})
      end

      adb.(["shell", "mkdir -p #{app_data}/otp/lib/elixir/ebin"])
      adb.(["shell", "mkdir -p #{app_data}/otp/lib/logger/ebin"])
      adb.(["shell", "mkdir -p #{app_data}/otp/lib/eex/ebin"])

      case adb.(["push", "#{elixir_lib}/elixir/ebin/.", "#{app_data}/otp/lib/elixir/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push elixir failed: #{String.slice(out, -300, 300)}"})
      end

      case adb.(["push", "#{elixir_lib}/logger/ebin/.", "#{app_data}/otp/lib/logger/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push logger failed: #{String.slice(out, -300, 300)}"})
      end

      case adb.(["push", "#{elixir_lib}/eex/ebin/.", "#{app_data}/otp/lib/eex/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push eex failed: #{String.slice(out, -300, 300)}"})
      end

      {uid_out, _} = adb.(["shell", "stat -c %u #{app_data}/.."])
      uid = String.trim(uid_out)
      if uid != "", do: adb.(["shell", "chown -R #{uid}:#{uid} #{app_data}"])

      :ok
    catch
      {:error, reason} -> {:error, reason}
    end
  end

  defp push_otp_runas(ctx, serial, bundle_id, app_data, otp_dir, elixir_lib) do
    stage_local = Path.join(System.tmp_dir!(), "dala_otp_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_otp.tar"

    try do
      tmp = Path.join(System.tmp_dir!(), "dala_otp_stage_#{serial}")
      File.rm_rf!(tmp)
      otp_tmp = Path.join(tmp, "otp")
      File.mkdir_p!(otp_tmp)

      run_shell_cmd("cp", ["-r", "#{otp_dir}/.", otp_tmp], ctx)

      File.mkdir_p!(Path.join(otp_tmp, "lib/elixir/ebin"))
      File.mkdir_p!(Path.join(otp_tmp, "lib/logger/ebin"))
      File.mkdir_p!(Path.join(otp_tmp, "lib/eex/ebin"))

      run_shell_cmd(
        "cp",
        ["-r", "#{elixir_lib}/elixir/ebin/.", Path.join(otp_tmp, "lib/elixir/ebin")],
        ctx
      )

      run_shell_cmd(
        "cp",
        ["-r", "#{elixir_lib}/logger/ebin/.", Path.join(otp_tmp, "lib/logger/ebin")],
        ctx
      )

      run_shell_cmd(
        "cp",
        ["-r", "#{elixir_lib}/eex/ebin/.", Path.join(otp_tmp, "lib/eex/ebin")],
        ctx
      )

      case run_shell_cmd("tar", ["cf", stage_local, "-C", tmp, "otp"], ctx,
             env: [{"COPYFILE_DISABLE", "1"}]
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "tar create failed: #{out}"})
      end

      case run_shell_cmd("adb", ["-s", serial, "push", stage_local, stage_device], ctx) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "adb push failed: #{out}"})
      end

      cmd =
        "run-as #{bundle_id} mkdir -p #{app_data} && " <>
          "run-as #{bundle_id} tar xf #{stage_device} -C #{app_data} 2>/dev/null; true"

      case run_shell_cmd("adb", ["-s", serial, "shell", cmd], ctx) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "run-as tar failed: #{out}"})
      end

      run_shell_cmd("adb", ["-s", serial, "shell", "rm -f #{stage_device}"], ctx)
      :ok
    catch
      {:error, reason} -> {:error, reason}
    after
      File.rm(stage_local)
      File.rm_rf(Path.join(System.tmp_dir!(), "dala_otp_stage_#{serial}"))
    end
  end

  defp parse_adb_serials(output) do
    DalaDev.Utils.parse_adb_devices_output(output)
  end

  # Filters a list of adb serials by `--device <id>`. The id is matched against
  # the serial directly, against an `IP:port` form (auto-strip `:5555`), and
  # against a bare IP for WiFi-adb devices. Returns all serials when device_id
  # is nil. Returns empty + warning if device_id matches no connected serial.
  @doc false
  @spec filter_serials([String.t()], String.t() | nil) :: [String.t()]
  defdelegate filter_serials(serials, id), to: DalaDev.Build.Targets

  # ── iOS ──────────────────────────────────────────────────────────────────────

  defp build_ios_targets(ctx, all_devices?, explicit?) do
    target = Keyword.get(ctx.opts, :target)

    physical_udid =
      cond do
        is_binary(ctx.device_id) and DalaDev.Build.Targets.ios_physical_udid?(ctx.device_id) ->
          ctx.device_id

        is_nil(ctx.device_id) ->
          discover_physical_ios(ctx)

        true ->
          nil
      end

    sim_script = File.exists?(Path.join(ctx.project_dir, "ios/build.sh"))
    toolchain? = ios_toolchain_available?(ctx)

    targets =
      case target do
        "ios-simulator" ->
          if toolchain? and sim_script, do: [:sim], else: []

        "ios-device" ->
          cond do
            not toolchain? -> []
            is_binary(physical_udid) -> [:physical]
            true -> [:physical_missing]
          end

        _ ->
          ios_build_targets(%{
            toolchain: toolchain?,
            sim_script: sim_script,
            physical_udid: physical_udid,
            all_devices: all_devices?
          })
      end

    cond do
      targets == [:physical_missing] ->
        [
          error_result(
            :ios,
            :physical,
            :config,
            "build.ios.device.missing_device",
            "iOS device target selected but no physical device UDID was resolved",
            detail:
              "Pass --device <udid> (or connect a single physical iOS device) when using --target ios-device.",
            remediation: [
              "Run `mix dala.devices` to find a UDID, then rerun with --target ios-device --device <udid>."
            ]
          )
        ]

      targets != [] ->
        Enum.map(targets, fn
          :physical -> build_ios_physical(ctx, physical_udid)
          :sim -> build_ios(ctx)
        end)

      not toolchain? and (explicit? or has_ios_scaffold?(ctx.project_dir)) ->
        if explicit? do
          [ios_toolchain_error(:simulator, ctx.project_dir)]
        else
          warn_skipped_ios()

          [
            skipped_result(
              :ios,
              :simulator,
              "build.ios.skipped",
              "iOS build skipped: Xcode command-line tools not available",
              remediation: ios_toolchain_remediation()
            )
          ]
        end

      explicit? and not has_ios_scaffold?(ctx.project_dir) and is_nil(physical_udid) ->
        [
          error_result(
            :ios,
            :simulator,
            :config,
            "build.ios.missing_scaffold",
            "iOS project scaffold was not found",
            detail:
              "Expected ios/build.sh in #{ctx.project_dir} for simulator builds, or a connected physical device for device builds.",
            remediation: [
              "Run `mix dala.install` to generate the iOS project scaffold.",
              "Install Xcode command-line tools if you intended an iOS build."
            ]
          )
        ]

      not has_ios_scaffold?(ctx.project_dir) and is_nil(physical_udid) ->
        [
          skipped_result(
            :ios,
            :simulator,
            "build.ios.skipped",
            "iOS build skipped: ios/build.sh not found",
            remediation: ["Run `mix dala.install` to generate the iOS project scaffold."]
          )
        ]

      true ->
        []
    end
  end

  defp has_ios_scaffold?(project_dir), do: File.exists?(Path.join(project_dir, "ios/build.sh"))

  defp build_ios(%{cfg: cfg} = ctx) do
    Output.info("  Building iOS simulator app...")

    with {:ok, ios_env} <- resolve_ios_env(ctx, :ios_simulator),
         :ok <- check_path(cfg[:dala_dir], "dala_dir"),
         :ok <- check_path(cfg[:elixir_lib], "elixir_lib"),
         {:ok, otp_root} <- ensure_otp(ctx, :ios_sim, nil),
         :ok <- validate_ios_sim_otp(otp_root, ios_env.arch) do
      env = [
        {"DALA_DIR", Path.expand(cfg[:dala_dir])},
        {"DALA_ELIXIR_LIB", Path.expand(cfg[:elixir_lib])},
        {"DALA_IOS_OTP_ROOT", otp_root},
        {"DALA_BUILD_ENV", ios_env.env},
        {"DALA_IOS_SIM_ARCH", ios_env.arch}
      ]

      env =
        env ++ if(Map.get(ctx, :install?, true), do: [], else: [{"DALA_BUILD_ONLY", "1"}])

      result =
        Evidence.run("bash", ["ios/build.sh"],
          env: env,
          cd: ctx.project_dir,
          stderr_to_stdout: true,
          exec: ctx.exec,
          log_dir: ctx.log_dir,
          stage: :build_script,
          label: "ios-sim-build"
        )

      maybe_print_output(result, ctx.opts)

      if result.ok do
        Result.new(
          :ios,
          :simulator,
          :ok,
          :complete,
          Diagnostic.ok("build.ios.simulator.ok", "iOS simulator build completed",
            data: %{
              platform: "ios",
              target: "simulator",
              stage: "complete",
              env: ios_env.env,
              arch: ios_env.arch
            }
          ),
          log_path: result.log_path
        )
      else
        classified =
          FailureClassifier.classify(:ios, :build_script, result, %{
            label: "iOS simulator build (ios/build.sh)",
            rerun: "(cd ios && bash build.sh)"
          })

        diag =
          Diagnostic.error("build.ios.simulator", classified.summary,
            detail: classified.detail,
            remediation: classified.remediation,
            log_path: result.log_path,
            data:
              Map.merge(
                %{
                  platform: "ios",
                  target: "simulator",
                  stage: "build_script",
                  command: result.display,
                  exit_code: result.exit_code,
                  excerpt: result.excerpt
                },
                classified.data
              )
          )

        Result.new(:ios, :simulator, :error, :build_script, diag, log_path: result.log_path)
      end
    else
      {:error, %Result{} = r} -> r
      {:error, reason} -> build_error_result(:ios, :simulator, :config, reason)
    end
  end

  # Physical iOS: compile for device SDK, bundle OTP, sign, install via devicectl.
  defp build_ios_physical(%{cfg: cfg} = ctx, udid) do
    install? = Map.get(ctx, :install?, true)
    udid_arg = udid || ""
    target_label = if install?, do: "device #{udid}", else: "device (build-only)"
    Output.info("  Building iOS app for physical #{target_label}...")

    with {:ok, ios_env} <- resolve_ios_env(ctx, :ios_device),
         {:ok, cfg} <- check_device_signing_config(cfg),
         {:ok, otp_root} <- ensure_otp(ctx, :ios_device, nil) do
      script = generate_build_device_sh(cfg, otp_root)
      script_path = Path.join([ctx.project_dir, "ios", "build_device.sh"])
      File.write!(script_path, script)
      File.chmod!(script_path, 0o755)

      env =
        build_device_env(cfg, otp_root) ++
          [{"DALA_BUILD_ENV", ios_env.env}] ++
          if(install?, do: [], else: [{"DALA_IOS_SKIP_INSTALL", "1"}])

      args = if install?, do: [script_path, udid], else: [script_path, udid_arg]

      result =
        Evidence.run("bash", args,
          env: env,
          cd: ctx.project_dir,
          stderr_to_stdout: true,
          exec: ctx.exec,
          log_dir: ctx.log_dir,
          stage: :build_script,
          label: "ios-device-build"
        )

      maybe_print_output(result, ctx.opts)

      if result.ok do
        detail =
          if install?,
            do: "Installed to device #{udid}.",
            else: "Signed .app artifact built (device install skipped)."

        Result.new(
          :ios,
          :physical,
          :ok,
          :complete,
          Diagnostic.ok("build.ios.device.ok", "iOS physical device build completed",
            detail: detail,
            data: %{
              platform: "ios",
              target: "physical",
              stage: "complete",
              device: udid,
              install: install?,
              env: ios_env.env,
              arch: ios_env.arch
            }
          ),
          log_path: result.log_path
        )
      else
        rerun =
          if install?,
            do: "(cd ios && bash build_device.sh #{udid})",
            else: "(cd ios && DALA_IOS_SKIP_INSTALL=1 bash build_device.sh)"

        classified =
          FailureClassifier.classify(:ios, :build_script, result, %{
            label: "iOS device build (ios/build_device.sh)",
            rerun: rerun
          })

        diag =
          Diagnostic.error("build.ios.device", classified.summary,
            detail: classified.detail,
            remediation: classified.remediation,
            log_path: result.log_path,
            data:
              Map.merge(
                %{
                  platform: "ios",
                  target: "physical",
                  stage: "build_script",
                  command: result.display,
                  exit_code: result.exit_code,
                  excerpt: result.excerpt,
                  device: udid,
                  install: install?
                },
                classified.data
              )
          )

        Result.new(:ios, :physical, :error, :build_script, diag, log_path: result.log_path)
      end
    else
      {:error, %Result{} = r} ->
        r

      {:error, reason} when is_binary(reason) ->
        # Signing/config errors are actionable config-stage errors.
        error_result(
          :ios,
          :physical,
          :signing,
          "build.ios.signing",
          "iOS signing/configuration failed",
          detail: reason,
          remediation: extract_remediation_lines(reason)
        )
    end
  end

  # ── iOS signing/profile helpers (unchanged public behavior) ──────────────────

  # Returns {:ok, cfg_with_signing} or {:error, reason}.
  defp resolve_ios_env(ctx, kind) do
    target =
      case {Keyword.get(ctx.opts, :target), kind} do
        {nil, :ios_simulator} -> nil
        {nil, :ios_device} -> "ios-device"
        {t, _} -> t
      end

    device =
      case {kind, ctx.device_id} do
        {:ios_device, id} when is_binary(id) -> id
        _ -> ctx.device_id
      end

    case DalaDev.Build.Targets.resolve_native_env(
           platform: :ios,
           target: target,
           device: device,
           ios_devices: Keyword.get(ctx.opts, :ios_devices, default_test_devices(ctx.opts)),
           host_arch: Keyword.get(ctx.opts, :host_arch)
         ) do
      {:ok, env} ->
        if (kind == :ios_simulator and env.env != "ios-simulator") or
             (kind == :ios_device and env.env != "ios-device") do
          {:error,
           error_result(
             :ios,
             if(kind == :ios_device, do: :physical, else: :simulator),
             :config,
             "build.ios.target",
             "Invalid iOS build target selection",
             detail: "Resolved env #{env.env} does not match requested #{kind}.",
             remediation: ["Pass a matching --target/--device combination."]
           )}
        else
          {:ok, env}
        end

      {:error, reason} ->
        {:error,
         error_result(
           :ios,
           if(kind == :ios_device, do: :physical, else: :simulator),
           :config,
           "build.ios.target",
           "Invalid iOS build target selection",
           detail: reason,
           remediation: ["Pass a valid --target (ios-simulator, ios-device) and/or --device."]
         )}
    end
  end

  # Avoid probing real connected devices in injected/test contexts.
  defp default_test_devices(opts) do
    if Keyword.has_key?(opts, :otp_downloader) or Keyword.has_key?(opts, :exec) do
      []
    else
      nil
    end
  end

  defp validate_ios_sim_otp(otp_root, arch) do
    case DalaDev.OtpDownloader.validate_ios_sim_arch(otp_root, arch) do
      :ok ->
        :ok

      {:error, %{message: message, expected_include_path: expected, arch: arch}} ->
        {:error,
         error_result(
           :ios,
           :simulator,
           :otp,
           "build.ios.otp_arch_mismatch",
           "iOS simulator OTP runtime architecture mismatch",
           detail: message,
           remediation: [
             "Provision an iOS simulator OTP runtime that includes #{arch} (#{expected}).",
             "Or rerun with a matching --target/arch selection."
           ],
           data: %{arch: arch, expected_include_path: expected, otp_root: otp_root}
         )}

      {:error, reason} when is_binary(reason) ->
        {:error,
         error_result(
           :ios,
           :simulator,
           :otp,
           "build.ios.otp_arch_mismatch",
           "iOS simulator OTP runtime architecture mismatch",
           detail: reason
         )}
    end
  end

  defp check_device_signing_config(cfg) do
    bundle_id = cfg[:bundle_id]

    with {:ok, identity} <- resolve_sign_identity(cfg[:ios_sign_identity], cfg[:ios_team_id]),
         {:ok, {profile_uuid, team_id}} <-
           resolve_profile_uuid(cfg[:ios_profile_uuid], bundle_id, cfg[:ios_team_id]) do
      {:ok,
       cfg
       |> Keyword.put(:ios_sign_identity, identity)
       |> Keyword.put(:ios_team_id, team_id)
       |> Keyword.put(:ios_profile_uuid, profile_uuid)}
    end
  end

  # Resolves signing identity. Returns {:ok, identity} or {:error, reason}.
  defp resolve_sign_identity(identity, _team_id) when is_binary(identity), do: {:ok, identity}

  defp resolve_sign_identity(_identity, _team_id) do
    case run_shell_cmd("security", ["find-identity", "-v", "-p", "codesigning"], nil) do
      {output, 0} ->
        identities =
          Regex.scan(Regex.compile!("\\d+\\) [0-9A-F]+ \"([^\"]+)\""), output)
          |> Enum.map(fn [_, full] -> full end)
          |> Enum.filter(&String.contains?(&1, "Apple Development"))
          |> Enum.uniq()

        case identities do
          [] ->
            {:error,
             """
             No Apple Development signing identity found in the keychain.

             One-time setup:
             1. Open Xcode → Settings → Accounts → add your Apple ID
             2. Select your team → click "Download Manual Profiles"
             3. Close Xcode

             This installs a development certificate into your Keychain so dala
             can sign device builds without Xcode.
             """}

          [identity] ->
            DalaDev.Output.info("  Auto-detected signing identity: #{identity}")

            {:ok, identity}

          many ->
            choices = Enum.map_join(many, "\n", &"    #{&1}")

            {:error,
             """
             Multiple signing identities found — add ios_sign_identity to dala.exs:

                 config :dala_dev,
                   ios_sign_identity: "Apple Development: you@example.com (XXXXXXXXXX)"

             Available identities:
             #{choices}
             """}
        end

      {out, _} ->
        {:error, "security find-identity failed: #{out}"}
    end
  end

  @doc false
  def merge_build_opts(cfg, opts) do
    case Keyword.get(opts, :ios_profile_uuid) do
      uuid when is_binary(uuid) and uuid != "" -> Keyword.put(cfg, :ios_profile_uuid, uuid)
      _ -> cfg
    end
  end

  # Resolves provisioning profile UUID + team ID from profiles on disk.
  # Returns {:ok, {uuid, team_id}} or {:error, reason}.
  # Team ID is read from the profile itself (more reliable than parsing the cert string).
  @doc false
  def resolve_profile_uuid(uuid, bundle_id, team_id),
    do: resolve_profile_uuid(uuid, bundle_id, team_id, [])

  @doc false
  def resolve_profile_uuid(uuid, _bundle_id, team_id, _opts)
      when is_binary(uuid) and is_binary(team_id),
      do: {:ok, {uuid, team_id}}

  def resolve_profile_uuid(uuid, bundle_id, _team_id, opts) do
    dirs = Keyword.get(opts, :profile_dirs, ios_profile_dirs())

    all_profiles =
      dirs
      |> Enum.flat_map(&Path.wildcard(Path.join(&1, "*.mobileprovision")))
      |> Enum.flat_map(&parse_mobileprovision/1)

    # Prefer exact bundle ID match; fall back to wildcard profiles (app_id "TEAMID.*")
    exact_profiles =
      Enum.filter(all_profiles, fn {_u, app_id, _team, _path, _mtime} ->
        String.ends_with?(app_id, ".#{bundle_id}")
      end)

    profiles =
      if exact_profiles != [] do
        exact_profiles
      else
        Enum.filter(all_profiles, fn {_u, app_id, _team, _path, _mtime} ->
          String.ends_with?(app_id, ".*")
        end)
      end

    candidates =
      if is_binary(uuid) do
        Enum.filter(profiles, fn {u, _, _, _, _} -> u == uuid end)
      else
        profiles
      end

    case candidates do
      [] ->
        if is_binary(uuid) do
          {:error,
           """
           Provisioning profile '#{uuid}' was not found for bundle ID '#{bundle_id}'.

           Set a valid installed profile UUID in dala.exs:

               config :dala_dev, ios_profile_uuid: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

           Or pass it for a single deploy:

               mix dala.deploy --native --ios-profile-uuid "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
           """}
        else
          {:error,
           """
           No provisioning profile found for bundle ID '#{bundle_id}'.

           One-time setup (only needed once per machine):
           1. Open Xcode
           2. Xcode → Settings → Accounts → add your Apple ID if not already listed
           3. Select your team → click "Download Manual Profiles"
           4. Close Xcode — you won't need to open it again

           After that, `mix dala.deploy --native` will find the profile automatically.

           If the bundle ID is not yet registered in your developer account:
               open https://developer.apple.com/account/resources/identifiers/list
           """}
        end

      [{found_uuid, app_id, team, _path, _mtime}] ->
        unless is_binary(uuid) do
          DalaDev.Output.info(
            "  Auto-detected provisioning profile: #{found_uuid} (team #{team})"
          )
        end

        if String.ends_with?(app_id, ".*") do
          DalaDev.Output.info(
            "    (using wildcard profile — run `mix dala.provision` to create a dedicated profile for #{bundle_id})"
          )
        end

        {:ok, {found_uuid, team}}

      many ->
        if is_binary(uuid) do
          choices =
            Enum.map_join(many, "\n", fn {u, app_id, _team, path, _mtime} ->
              "    #{u}  (#{app_id})  #{Path.basename(path)}"
            end)

          {:error,
           """
           Provisioning profile '#{uuid}' matched multiple installed profiles for '#{bundle_id}'.

           Matching profiles:
           #{choices}

           Keep only one matching profile installed, or set a unique ios_profile_uuid.
           """}
        else
          maybe_auto_select_equivalent_profiles(many, bundle_id)
        end
    end
  end

  defp maybe_auto_select_equivalent_profiles(candidates, bundle_id) do
    app_ids =
      candidates |> Enum.map(fn {_u, app_id, _team, _path, _mtime} -> app_id end) |> Enum.uniq()

    teams =
      candidates |> Enum.map(fn {_u, _app_id, team, _path, _mtime} -> team end) |> Enum.uniq()

    if length(app_ids) == 1 and length(teams) == 1 do
      {selected_uuid, _app_id, selected_team, _path, _mtime} =
        selected =
        candidates
        |> Enum.sort_by(fn {u, _app_id, _team, _path, mtime} -> {mtime, u} end, :desc)
        |> hd()

      others = Enum.reject(candidates, fn {u, _, _, _, _} -> u == selected_uuid end)

      DalaDev.Output.warn(
        "  Multiple provisioning profiles match '#{bundle_id}' (same app ID/team); auto-selecting newest: #{selected_uuid}"
      )

      Enum.each(others, fn {u, _app_id, _team, path, _mtime} ->
        DalaDev.Output.warn("    other match: #{u}  #{Path.basename(path)}")
      end)

      DalaDev.Output.warn(
        "    Pin with: config :dala_dev, ios_profile_uuid: \"#{selected_uuid}\" (or --ios-profile-uuid)"
      )

      if String.ends_with?(elem(selected, 1), ".*") do
        DalaDev.Output.info(
          "    (using wildcard profile — run `mix dala.provision` to create a dedicated profile for #{bundle_id})"
        )
      end

      {:ok, {selected_uuid, selected_team}}
    else
      choices =
        Enum.map_join(candidates, "\n", fn {u, app_id, team, path, _mtime} ->
          "    #{u}  (#{app_id}, team #{team})  #{Path.basename(path)}"
        end)

      {:error,
       """
       Multiple provisioning profiles match '#{bundle_id}' and auto-selection is not safe.

       Set ios_profile_uuid in dala.exs:

           config :dala_dev, ios_profile_uuid: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

       Or pass it for a single deploy:

           mix dala.deploy --native --ios-profile-uuid "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

       Matching profiles:
       #{choices}
       """}
    end
  end

  defp ios_profile_dirs do
    Process.get(:dala_ios_profile_dirs, [
      Path.expand("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
      Path.expand("~/Library/MobileDevice/Provisioning Profiles")
    ])
  end

  # Parses a .mobileprovision file (DER-wrapped plist) and returns
  # [{uuid, app_id, team_id, path, mtime}] for deterministic selection.
  # The plist XML is embedded as plain text inside the DER envelope.
  defp parse_mobileprovision(path) do
    with {:ok, data} <- File.read(path),
         {s, _} <- :binary.match(data, "<?xml"),
         {e, len} <- :binary.match(data, "</plist>") do
      xml = binary_part(data, s, e - s + len)
      uuid_match = Regex.run(Regex.compile!("<key>UUID</key>\\s*<string>([^<]+)</string>"), xml)

      bundle_match =
        Regex.run(
          Regex.compile!("<key>application-identifier</key>\\s*<string>([^<]+)</string>"),
          xml
        )

      team_match =
        Regex.run(
          Regex.compile!("<key>TeamIdentifier</key>\\s*<array>\\s*<string>([^<]+)</string>"),
          xml
        )

      case {uuid_match, bundle_match, team_match} do
        {[_, u], [_, b], [_, t]} ->
          mtime =
            case File.stat(path) do
              {:ok, %File.Stat{mtime: mtime}} -> mtime
              _ -> {{1970, 1, 1}, {0, 0, 0}}
            end

          [{String.trim(u), String.trim(b), String.trim(t), path, mtime}]

        _ ->
          []
      end
    else
      _ -> []
    end
  end

  defp build_device_env(cfg, otp_root) do
    app_atom = Mix.Project.config()[:app]
    app_name = app_atom |> to_string() |> Macro.camelize()
    app_module = to_string(app_atom)
    elixir_lib = DalaDev.Build.Config.resolve_elixir_lib(cfg[:elixir_lib])
    # The iOS device OTP cache (under ~/.dala/cache/otp-ios-device-<hash>/) ships
    # the EPMD source files needed for static EPMD compilation, so the cache dir
    # itself is the EPMD build root. The `ios_epmd_build_src` config remains as
    # an escape hatch for advanced users pointing at a custom OTP tree.
    epmd_src = cfg[:ios_epmd_build_src] || otp_root

    [
      {"DALA_DIR", Path.expand(cfg[:dala_dir])},
      {"DALA_ELIXIR_LIB", Path.expand(elixir_lib)},
      {"DALA_IOS_DEVICE_OTP_ROOT", otp_root},
      {"DALA_IOS_EPMD_BUILD_SRC", epmd_src},
      {"DALA_IOS_BUNDLE_ID", cfg[:bundle_id]},
      {"DALA_IOS_TEAM_ID", cfg[:ios_team_id]},
      {"DALA_IOS_SIGN_IDENTITY", cfg[:ios_sign_identity]},
      {"DALA_IOS_PROFILE_UUID", cfg[:ios_profile_uuid]},
      {"DALA_APP_NAME", app_name},
      {"DALA_APP_MODULE", app_module}
    ]
  end

  defp generate_build_device_sh(_cfg, _otp_root), do: DalaDev.Build.Ios.Script.build_device_sh()

  # ── Public helpers / seams ───────────────────────────────────────────────────

  @doc """
  Returns the UDID of the sole connected physical iOS device, or nil.
  When exactly one physical device is connected, it can be used automatically.
  With zero or 2+ physical devices, returns nil.
  """
  @spec detect_physical_ios() :: String.t() | nil
  defdelegate detect_physical_ios(), to: DalaDev.Build.Targets

  @doc """
  When `--device <id>` is given, narrow `platforms` to just the platform
  the device lives on. Drops Android when the id resolves to an iOS
  device (sim or physical), drops iOS otherwise.

  Public so `mix dala.deploy` can apply the same narrowing before calling
  `DalaDev.Deployer.deploy_all/1` — otherwise the deployer's per-platform
  `filter_by_device_id` complains "No device matched" against the
  irrelevant platform even though the build itself was correctly
  targeted.

  Returns `platforms` unchanged when `device_id` is nil.
  """
  @spec narrow_platforms_for_device([atom()], String.t() | nil) :: [atom()]
  defdelegate narrow_platforms_for_device(platforms, device_id), to: DalaDev.Build.Targets

  @doc """
  Variant that takes an iOS-discovery function so tests (and other
  callers that already have the device list in hand) can avoid the
  network-bound `IOS.list_devices/0` LAN scan.

  The lister is called at most once per invocation; both `ios_device?`
  and the physical-UDID format fallback consume the same result.
  """
  @spec narrow_platforms_for_device([atom()], String.t() | nil, (-> [DalaDev.Device.t()])) ::
          [atom()]
  defdelegate narrow_platforms_for_device(platforms, device_id, lister),
    to: DalaDev.Build.Targets

  @doc false
  @spec ios_build_targets(%{
          toolchain: boolean(),
          sim_script: boolean(),
          physical_udid: String.t() | nil,
          all_devices: boolean()
        }) :: [:physical | :sim]
  defdelegate ios_build_targets(map), to: DalaDev.Build.Targets

  # ── Toolchain availability ──────────────────────────────────────────────────

  @doc """
  Returns true when the Android build toolchain looks usable from the given
  project directory. Three signals must all be present:

    1. `adb` is on PATH (build needs it to install the APK after Gradle)
    2. `<project_dir>/android/local.properties` exists and sets `sdk.dir`
    3. The directory `sdk.dir` points at exists on disk

  Returns false otherwise so the deploy can skip Android cleanly instead of
  failing late inside Gradle. Pure of side effects.
  """
  @spec android_toolchain_available?(String.t()) :: boolean()
  defdelegate android_toolchain_available?(project_dir \\ File.cwd!()),
    to: DalaDev.Build.Targets

  @doc """
  Returns true when an iOS build is feasible: macOS host with `xcrun`
  installed. Linux/Windows always returns false. Pure of side effects.
  """
  @spec ios_toolchain_available?() :: boolean()
  defdelegate ios_toolchain_available?(), to: DalaDev.Build.Targets

  @doc false
  @spec read_sdk_dir(String.t()) :: {:ok, String.t()} | :error
  defdelegate read_sdk_dir(project_dir), to: DalaDev.Build.Config

  defp android_toolchain_available?(ctx, project_dir) do
    case Keyword.get(ctx.opts, :android_toolchain_available?) do
      fun when is_function(fun, 1) -> fun.(project_dir)
      fun when is_function(fun, 0) -> fun.()
      val when is_boolean(val) -> val
      _ -> android_toolchain_available?(project_dir)
    end
  end

  defp ios_toolchain_available?(ctx) do
    case Keyword.get(ctx.opts, :ios_toolchain_available?) do
      fun when is_function(fun, 0) -> fun.()
      val when is_boolean(val) -> val
      _ -> ios_toolchain_available?()
    end
  end

  defp discover_physical_ios(ctx) do
    case Keyword.get(ctx.opts, :discover_physical_ios) do
      fun when is_function(fun, 0) -> fun.()
      _ -> DalaDev.Build.Targets.detect_physical_ios()
    end
  end

  defp warn_skipped_android(project_dir) do
    Output.warn("  ⚠  Skipping Android build — toolchain not detected")

    cond do
      not adb_available?() ->
        Output.info("     `adb` not found on PATH. Install Android Studio (it bundles")
        Output.info("     adb) or platform-tools, then re-run.")

      not File.exists?(Path.join([project_dir, "android", "local.properties"])) ->
        Output.info("     android/local.properties is missing. Run `mix dala.install`")
        Output.info("     to generate it (auto-detects ANDROID_HOME / Android Studio).")

      true ->
        Output.info("     android/local.properties has no `sdk.dir` set. Either:")
        Output.info("       export ANDROID_HOME=/path/to/android/sdk && mix dala.install")
        Output.info("     or edit android/local.properties and add a sdk.dir= line.")
    end
  end

  defp warn_skipped_ios do
    Output.warn("  ⚠  Skipping iOS build — Xcode command-line tools not detected")

    if macos?() do
      Output.info("     Install Xcode and run `xcode-select --install`, then re-run.")
    else
      Output.info("     iOS builds require macOS.")
    end
  end

  defp android_toolchain_error(target, project_dir) do
    detail = android_toolchain_detail(project_dir)

    error_result(
      :android,
      target,
      :config,
      "build.android.toolchain_missing",
      "Android build requested but toolchain is unavailable",
      detail: detail,
      remediation: android_toolchain_remediation(project_dir)
    )
  end

  defp android_toolchain_detail(project_dir) do
    cond do
      not adb_available?() ->
        "`adb` was not found on PATH."

      not File.exists?(Path.join([project_dir, "android", "local.properties"])) ->
        "android/local.properties is missing."

      true ->
        "android/local.properties is missing a valid `sdk.dir`."
    end
  end

  defp android_toolchain_remediation(project_dir) do
    cond do
      not adb_available?() ->
        [
          "Install Android platform-tools and ensure `adb` is on PATH.",
          "Run `mix dala.doctor --section Tools`."
        ]

      not File.exists?(Path.join([project_dir, "android", "local.properties"])) ->
        [
          "Run `mix dala.install` to generate android/local.properties.",
          "Or set ANDROID_HOME/ANDROID_SDK_ROOT and rerun `mix dala.install`."
        ]

      true ->
        [
          "Set `sdk.dir` in android/local.properties or export ANDROID_HOME.",
          "Run `mix dala.doctor --section Tools`."
        ]
    end
  end

  defp ios_toolchain_error(target, _project_dir) do
    error_result(
      :ios,
      target,
      :config,
      "build.ios.toolchain_missing",
      "iOS build requested but Xcode command-line tools are unavailable",
      detail: if(macos?(), do: "`xcrun` was not found.", else: "iOS builds require macOS."),
      remediation: ios_toolchain_remediation()
    )
  end

  defp ios_toolchain_remediation do
    if macos?() do
      [
        "Install Xcode command-line tools (`xcode-select --install`).",
        "Run `mix dala.doctor --section Tools`."
      ]
    else
      ["Run the iOS build on macOS with Xcode installed."]
    end
  end

  # ── OTP / commands ───────────────────────────────────────────────────────────

  defp otp_opts(opts, abi) do
    base =
      []
      |> maybe_put_opt(:local_tarball, opts[:otp_tarball] || opts[:local_tarball])
      |> maybe_put_opt(:local_tarball_dir, opts[:otp_tarball_dir] || opts[:local_tarball_dir])
      |> maybe_put_opt(:otp_source, opts[:otp_source])

    overrides = Keyword.get(opts, :android_otp_overrides, %{})

    if is_binary(abi) and is_map(overrides) and is_binary(Map.get(overrides, abi)) do
      Keyword.put(base, :runtime_dir, Map.get(overrides, abi))
    else
      base
    end
  end

  defp maybe_put_opt(opts, _k, nil), do: opts
  defp maybe_put_opt(opts, _k, ""), do: opts
  defp maybe_put_opt(opts, k, v), do: Keyword.put(opts, k, v)

  defp ensure_otp(ctx, kind, abi) do
    otp_opts = otp_opts(ctx.opts, abi)

    result =
      case {kind, abi} do
        {:android, abi} -> ctx.otp.ensure_android(abi, otp_opts)
        {:ios_sim, _} -> ctx.otp.ensure_ios_sim(otp_opts)
        {:ios_device, _} -> ctx.otp.ensure_ios_device(otp_opts)
      end

    case result do
      {:ok, path} ->
        {:ok, path}

      {:error, reason} ->
        {platform, target} = otp_target(kind)
        message = if is_binary(reason), do: reason, else: inspect(reason)
        fallback_failed? = String.contains?(message, "Local OTP build fallback")

        remediation =
          if fallback_failed? do
            [
              "Check network access to GitHub releases (prebuilt download failed).",
              "Use explicit OTP package workflow: `mix dala.otp status`, `mix dala.otp import --target <target> --tarball <path>`, or `mix dala.otp build --target <target> --source <otp-source>`.",
              "Or use local fallback env vars: DALA_OTP_SOURCE (default ~/code/otp), DALA_OTP_LOCAL_TARBALL_DIR / ~/.dala/cache.",
              "To skip local fallback, set DALA_OTP_LOCAL_BUILD_FALLBACK=0 and retry after fixing download access."
            ]
          else
            [
              "Check network access to GitHub releases.",
              "Use `mix dala.otp status` to inspect cached OTP runtimes, or `mix dala.otp import/build` to provision locally.",
              "Run `mix dala.doctor --section \"OTP Cache\"`.",
              "Retry the build after the download issue is fixed."
            ]
          end

        {:error,
         error_result(
           platform,
           target,
           :otp,
           "build.#{platform}.otp",
           "Failed to prepare OTP runtime",
           detail: message,
           remediation: remediation
         )}
    end
  end

  defp otp_target(:android), do: {:android, :debug}
  defp otp_target(:ios_sim), do: {:ios, :simulator}
  defp otp_target(:ios_device), do: {:ios, :physical}

  defp run_shell_cmd(cmd, args, ctx, opts \\ []) do
    exec = if is_map(ctx), do: Map.get(ctx, :exec), else: nil
    sys_opts = Keyword.take(opts, [:cd, :env, :stderr_to_stdout])

    cond do
      is_function(exec, 3) ->
        case exec.(cmd, args, Keyword.merge([stderr_to_stdout: true], sys_opts)) do
          {output, code} when is_integer(code) -> {to_string(output || ""), code}
          {:ok, {output, code}} -> {to_string(output || ""), code}
          other -> {inspect(other), 1}
        end

      is_function(exec, 2) ->
        case exec.(cmd, args) do
          {output, code} when is_integer(code) -> {to_string(output || ""), code}
          other -> {inspect(other), 1}
        end

      true ->
        case System.cmd(cmd, args, Keyword.merge([stderr_to_stdout: true], sys_opts)) do
          {output, code} -> {output, code}
        end
    end
  rescue
    e -> {Exception.message(e), 127}
  end

  defp sleep(ctx, ms) do
    fun = if is_map(ctx), do: Map.get(ctx, :sleep), else: nil

    cond do
      is_function(fun, 1) -> fun.(ms)
      true -> :timer.sleep(ms)
    end
  end

  # ── Result / reporting helpers ───────────────────────────────────────────────

  defp error_result(platform, target, stage, id, summary, opts) do
    detail = Keyword.get(opts, :detail)
    remediation = Keyword.get(opts, :remediation, [])

    data =
      Keyword.get(opts, :data, %{})
      |> Map.merge(%{platform: platform, target: target, stage: stage})

    log_path = Keyword.get(opts, :log_path)

    Result.new(
      platform,
      target,
      :error,
      stage,
      Diagnostic.error(id, summary,
        detail: detail,
        remediation: remediation,
        log_path: log_path,
        data: data
      ),
      log_path: log_path
    )
  end

  defp skipped_result(platform, target, id, summary, opts) do
    detail = Keyword.get(opts, :detail)
    remediation = Keyword.get(opts, :remediation, [])

    data =
      Keyword.get(opts, :data, %{})
      |> Map.merge(%{platform: platform, target: target, stage: :config, skipped: true})

    Result.new(
      platform,
      target,
      :skipped,
      :config,
      Diagnostic.warn(id, summary, detail: detail, remediation: remediation, data: data)
    )
  end

  defp build_error_result(platform, target, stage, reason) do
    {id, summary, detail, remediation} = normalize_reason(platform, stage, reason)

    error_result(platform, target, stage, id, summary,
      detail: detail,
      remediation: remediation
    )
  end

  defp normalize_reason(platform, stage, %Result{} = result),
    do:
      {"build.#{platform}.#{stage}", result.diagnostic.summary, result.diagnostic.detail,
       result.diagnostic.remediation || []}

  defp normalize_reason(platform, stage, reason) when is_binary(reason) do
    {"build.#{platform}.#{stage}", reason, nil, default_remediation(platform, stage, reason)}
  end

  defp normalize_reason(platform, stage, reason) do
    msg = inspect(reason)

    {"build.#{platform}.#{stage}", "Native build failed", msg,
     default_remediation(platform, stage, msg)}
  end

  defp default_remediation(_platform, _stage, reason) when is_binary(reason) do
    [
      "Run `mix dala.doctor --section Build` to check the local build environment.",
      "Fix the reported issue and rerun `mix dala.deploy --native`."
    ]
  end

  defp extract_remediation_lines(reason) when is_binary(reason) do
    reason
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.take(8)
  end

  defp print_report(%Report{} = report) do
    Enum.each(report.results, fn
      %Result{status: :ok, diagnostic: diag} ->
        Output.success("  ✓ #{diag.summary}")

      %Result{status: :skipped, diagnostic: diag} ->
        Output.warn("  • #{diag.summary}")

      %Result{status: :error, diagnostic: diag} ->
        Output.error("  ✗ #{diag.summary}")
        if is_binary(diag.detail) and diag.detail != "", do: Output.info("    #{diag.detail}")

        if is_binary(diag.log_path) and diag.log_path != "",
          do: Output.info("    Log: #{diag.log_path}")

        Enum.each(List.wrap(diag.remediation), fn fix -> Output.hint(fix) end)
    end)
  end

  defp maybe_print_output(%Evidence.Result{output: output}, opts) when is_binary(output) do
    verbose? = Keyword.get(opts, :verbose, Output.verbose?())

    cond do
      Output.json?() -> :ok
      Output.quiet?() -> :ok
      verbose? and output != "" -> Output.info(output)
      true -> :ok
    end
  end

  defp maybe_print_output(_, _), do: :ok

  defp first_log_path(devices) do
    Enum.find_value(devices, fn d -> d.log_path end)
  end

  defp adb_available?, do: DalaDev.Utils.adb_available?()
  defp macos?, do: match?({:unix, :darwin}, :os.type())

  defp format_size(bytes) when bytes >= 1024 * 1024 do
    :io_lib.format("~.1fM", [bytes / (1024 * 1024)]) |> List.flatten() |> to_string()
  end

  defp format_size(bytes) when bytes >= 1024 do
    :io_lib.format("~.1fK", [bytes / 1024]) |> List.flatten() |> to_string()
  end

  defp format_size(bytes), do: "#{bytes}B"

  # ── Config ───────────────────────────────────────────────────────────────────

  @doc false
  @spec __load_config__() :: keyword()
  def __load_config__, do: DalaDev.Build.Config.load_config()

  @doc false
  # Test seam: same as `__load_config__/0` but reads config from an explicit
  # project directory, so tests don't have to mutate the VM-global CWD.
  @spec __load_config_in__(String.t()) :: keyword()
  def __load_config_in__(project_dir), do: DalaDev.Build.Config.load_config(project_dir)

  @doc false
  @spec __resolve_elixir_lib__(term()) :: String.t()
  def __resolve_elixir_lib__(configured), do: DalaDev.Build.Config.resolve_elixir_lib(configured)

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp check_path(path, key) do
    expanded = if is_binary(path), do: Path.expand(path), else: path

    cond do
      is_nil(path) or path =~ "/path/to/" ->
        {:error, "#{key} not configured in dala.exs — run `mix dala.doctor` for setup help"}

      not File.exists?(expanded) ->
        {:error, "#{key} path not found: #{path} — run `mix dala.doctor` to diagnose"}

      true ->
        :ok
    end
  end
end
