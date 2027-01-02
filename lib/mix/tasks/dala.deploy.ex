defmodule Mix.Tasks.Dala.Deploy do
  use Mix.Task

  @shortdoc "Build and deploy to all connected dala devices"

  @moduledoc """
  Compiles the project then pushes BEAM files to all connected
  Android devices and iOS simulators.

  ## Modes

  **Fast deploy** (default) — push BEAMs + restart. Use this for day-to-day
  Elixir code changes. Requires the native app already installed on device.

      mix dala.deploy

  **Full deploy** — build native binary + install APK/app + push BEAMs.
  Use this the first time, or after changes to native C/Java/Swift code.

      mix dala.deploy --native

  ## Options

    * `--native`                — build native binaries before pushing BEAMs
    * `--no-restart`            — push BEAMs but don't restart the app
    * `--device <id>`           — target a specific device; use `mix dala.devices` to find IDs
    * `--ios-profile-uuid <id>` — provisioning profile UUID for physical iOS builds (overrides dala.exs for this run)
    * `--schedulers <N>`        — set BEAM scheduler count (saved to dala.exs)
    * `--beam-flags "<flags>"`  — arbitrary BEAM flags string (saved to dala.exs)
    * `--skip-preflight`        — run preflight and report diagnostics, but continue past preflight errors (local recovery/diagnosis only; does not make incompatible runtimes compatible)
    * `--dry-run`               — show what would be deployed without deploying
    * `--quiet`                 — suppress non-essential output (errors only)
    * `--verbose`               — include command/build evidence
    * `--json`                  — emit machine-readable JSON summary

  ## BEAM scheduler tuning

  The default native build uses `1:1` (single scheduler) for battery efficiency.
  Override for the current deploy and all future deploys until changed:

      # Pin to 2 schedulers
      mix dala.deploy --schedulers 2

      # Let BEAM auto-detect — one scheduler per logical core
      mix dala.deploy --schedulers 0

      # Arbitrary flags (replaces --schedulers)
      mix dala.deploy --beam-flags "-S 4:4 -A 4"

  The chosen value is written to `dala.exs` under `beam_flags:` and reused on
  subsequent `mix dala.deploy` runs that don't pass either flag. The flags are
  written alongside the BEAMs as a `dala_beam_flags` file that the native launcher
  reads at startup — no APK/app rebuild required.
  """

  alias DalaDev.{Diagnostic, Diagnostics, Doctor, Prebuild}

  @switches [
    native: :boolean,
    restart: :boolean,
    android: :boolean,
    ios: :boolean,
    device: :string,
    all: :boolean,
    ios_profile_uuid: :string,
    target: :string,
    schedulers: :integer,
    beam_flags: :string,
    quiet: :boolean,
    verbose: :boolean,
    json: :boolean,
    dry_run: :boolean,
    skip_preflight: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, _, _} = DalaDev.CLI.parse(args, switches: @switches)

      DalaDev.CLI.configure_output(opts)

      restart = Keyword.get(opts, :restart, true)
      native = Keyword.get(opts, :native, false)
      device_id = opts[:device]
      deploy_all_devices? = Keyword.get(opts, :all, false)
      platforms = resolve_platforms(opts)
      explicit_platforms = explicit_platforms(opts)

      platforms =
        if deploy_all_devices? do
          platforms
        else
          DalaDev.NativeBuild.narrow_platforms_for_device(platforms, device_id)
        end

      # Dry-run is side-effect free: no deps.get, no compile, no beam flag save, no build, no device commands.
      if opts[:dry_run] do
        run_dry_run(opts, platforms, explicit_platforms, device_id, deploy_all_devices?, native)
      else
        run_real(
          opts,
          platforms,
          explicit_platforms,
          device_id,
          deploy_all_devices?,
          native,
          restart
        )
      end
    end
  end

  defp run_real(
         opts,
         platforms,
         explicit_platforms,
         device_id,
         deploy_all_devices?,
         native,
         restart
       ) do
    effective_device_id =
      effective_device_id(opts, platforms, device_id, deploy_all_devices?, native)

    DalaDev.Output.info("")
    if deploy_all_devices?, do: DalaDev.Output.info("--all: targeting every connected device")

    prebuild =
      if native,
        do: run_prebuild(platforms, opts),
        else: %{ok: true, status: :noop, items: [], errors: []}

    if prebuild.errors != [] do
      emit_failure(
        %{preflight: [], build: nil, report: nil, prebuild: prebuild},
        opts,
        "Native prebuild failed"
      )
    end

    preflight = run_preflight(platforms, native, opts)
    preflight_errors = Enum.filter(preflight, &(&1.severity == :error))
    skip_preflight = Keyword.get(opts, :skip_preflight, false)
    preflight_overridden = skip_preflight and preflight_errors != []

    if preflight_errors != [] and not skip_preflight do
      emit_failure(
        %{
          preflight: preflight,
          build: nil,
          report: nil,
          prebuild: prebuild,
          preflight_overridden: false
        },
        opts,
        "Preflight failed"
      )
    end

    if preflight_overridden do
      DalaDev.Output.warn(
        "Preflight reported #{length(preflight_errors)} error(s) but --skip-preflight was set; continuing (local recovery/diagnosis only)."
      )

      unless opts[:json] do
        Diagnostics.render(
          Enum.filter(preflight, &(&1.severity in [:error, :warn])),
          verbose: DalaDev.Output.verbose?()
        )
      end
    end

    beam_flags = resolve_beam_flags(opts, persist: true)

    if native do
      DalaDev.Output.step("Fetching dependencies")

      case run_mix_deps_get() do
        :ok ->
          :ok

        {:error, diag} ->
          emit_failure(
            %{
              preflight: preflight,
              build: nil,
              report: nil,
              preflight_overridden: preflight_overridden
            },
            opts,
            "Dependency fetch failed",
            extra_diagnostics: [diag]
          )
      end
    end

    run_compile()

    build_report =
      if native do
        validate_target_platform!(opts[:target], platforms)

        DalaDev.NativeBuild.build_all_report(
          native_build_opts(opts, platforms, effective_device_id, deploy_all_devices?) ++
            [explicit_platforms: explicit_platforms]
        )
      else
        nil
      end

    if (native and build_report) && not build_report.ok do
      emit_failure(
        %{
          preflight: preflight,
          build: build_report,
          report: nil,
          preflight_overridden: preflight_overridden
        },
        opts,
        "Native build failed"
      )
    end

    report =
      DalaDev.Output.timed("Deploying to devices", fn ->
        DalaDev.Deployer.deploy_all_report(
          restart: restart,
          platforms: platforms,
          force_fs: native,
          device: if(deploy_all_devices?, do: nil, else: device_id),
          ios_device: effective_device_id,
          beam_flags: beam_flags
        )
      end)

    report = %{
      report
      | preflight: preflight,
        build: build_report,
        preflight_overridden: preflight_overridden,
        diagnostics: report.diagnostics ++ preflight ++ build_diags(build_report)
    }

    emit_result(report, opts, restart)
  end

  defp run_dry_run(opts, platforms, explicit_platforms, device_id, deploy_all_devices?, native) do
    DalaDev.Output.step("Dry run — no changes will be made")

    effective_device_id =
      effective_device_id(opts, platforms, device_id, deploy_all_devices?, native)

    beam_flags_plan = planned_beam_flags(opts)

    discovered = discover_devices(platforms, if(deploy_all_devices?, do: nil, else: device_id))
    {usable, skipped} = Enum.split_with(discovered, &usable_target?/1)

    DalaDev.Output.info("  Platforms: #{Enum.map_join(platforms, ", ", &to_string/1)}")

    DalaDev.Output.info(
      "  Native build: #{if(native, do: "yes (#{Enum.map_join(platforms, ", ", &to_string/1)})", else: "no")}"
    )

    existing_flags =
      try do
        DalaDev.Config.load_dala_config()[:beam_flags]
      rescue
        _ -> nil
      end

    if beam_flags_plan do
      DalaDev.Output.info("  Beam flags (would save to dala.exs): #{beam_flags_plan}")
    else
      if existing_flags, do: DalaDev.Output.info("  Beam flags: #{existing_flags} (existing)")
    end

    stages =
      if native do
        [
          %{
            name: "build",
            detail: "build native artifacts for #{Enum.map_join(platforms, ", ", &to_string/1)}"
          },
          %{
            name: "install",
            detail: "install/provision built artifacts on selected devices when supported"
          },
          %{name: "deploy", detail: "push BEAMs and restart/reload as configured"}
        ]
      else
        [%{name: "deploy", detail: "push BEAMs and restart/reload as configured"}]
      end

    Enum.each(stages, fn stage ->
      DalaDev.Output.info("  stage: #{stage.name} — #{stage.detail}")
    end)

    Enum.each(skipped, fn d ->
      DalaDev.Output.warn("  skipped: #{d.name || d.serial} (#{d.status})")
    end)

    if usable == [] do
      DalaDev.Output.warn(
        "No devices found (no usable targets) for platforms: #{inspect(platforms)}"
      )

      DalaDev.Output.hint("Run `mix dala.devices` to see what's connected")
    else
      Enum.each(usable, fn d ->
        DalaDev.Output.info("  would deploy to: #{DalaDev.Device.summary(d)}")
      end)

      beam_dirs = DalaDev.Deployer.collect_beam_dirs()
      DalaDev.Output.info("  would push #{DalaDev.Deployer.count_beams(beam_dirs)} BEAM file(s)")
    end

    preflight = run_preflight(platforms, native, Keyword.put(opts, :dry_run, true))
    preflight_errors = Enum.filter(preflight, &(&1.severity == :error))
    skip_preflight = Keyword.get(opts, :skip_preflight, false)
    preflight_overridden = skip_preflight and preflight_errors != []

    blocking_preflight? = preflight_errors != [] and not skip_preflight

    json_payload = %{
      "ok" => not blocking_preflight?,
      "status" => if(blocking_preflight?, do: "error", else: "ok"),
      "exit_code" => if(blocking_preflight?, do: 1, else: 0),
      "dry_run" => true,
      "preflight_overridden" => preflight_overridden,
      "platforms" => Enum.map(platforms, &Atom.to_string/1),
      "explicit_platforms" => Enum.map(explicit_platforms, &Atom.to_string/1),
      "native_build_plan" =>
        if(native,
          do: %{
            "enabled" => true,
            "platforms" => Enum.map(platforms, &Atom.to_string/1),
            "device" => effective_device_id
          },
          else: %{"enabled" => false}
        ),
      "stages" =>
        Enum.map(stages, fn stage -> %{"name" => stage.name, "detail" => stage.detail} end),
      "beam_flags" => %{
        "would_save" => beam_flags_plan,
        "existing" => existing_flags,
        "persisted" => false
      },
      "preflight" => Diagnostics.to_map(preflight),
      "targets" => Enum.map(usable, &device_json/1),
      "skipped" => Enum.map(skipped, &skipped_device_json/1),
      "diagnostics" => Diagnostics.to_map(preflight)
    }

    if opts[:json] do
      DalaDev.Output.json(json_payload)
    else
      if preflight_overridden do
        DalaDev.Output.warn(
          "Preflight reported #{length(preflight_errors)} error(s) but --skip-preflight was set; dry-run would continue (local recovery/diagnosis only)."
        )

        Diagnostics.render(
          Enum.filter(preflight, &(&1.severity in [:error, :warn])),
          verbose: DalaDev.Output.verbose?()
        )

        DalaDev.Output.success("Dry run complete — nothing was deployed")
      else
        if blocking_preflight? do
          Diagnostics.render(
            Enum.filter(preflight, &(&1.severity in [:error, :warn])),
            verbose: DalaDev.Output.verbose?()
          )

          DalaDev.Output.error("Dry run preflight failed")
        else
          DalaDev.Output.success("Dry run complete — nothing was deployed")
        end
      end
    end

    :ok
  end

  defp emit_result(report, opts, restart) do
    report = recompute_report(report)

    if opts[:json] do
      DalaDev.Output.json(DalaDev.Deploy.Report.to_map(report))
    else
      summarize(report, restart)
    end

    unless report.ok do
      Mix.raise("Deploy failed")
    end

    :ok
  end

  defp emit_failure(
         %{preflight: preflight, build: build, report: report} = failure,
         opts,
         message,
         extra_opts \\ []
       ) do
    extra = Keyword.get(extra_opts, :extra_diagnostics, [])
    diagnostics = (preflight || []) ++ build_diags(build) ++ report_diags(report) ++ extra
    prebuild = Map.get(failure, :prebuild)
    preflight_overridden = Map.get(failure, :preflight_overridden, false)

    payload = %{
      "ok" => false,
      "status" => "error",
      "exit_code" => 1,
      "preflight_overridden" => preflight_overridden,
      "prebuild" => prebuild_payload(prebuild),
      "preflight" => Diagnostics.to_map(preflight || []),
      "build" => build_to_map(build),
      "deploy" => report_to_deploy_map(report),
      "diagnostics" => Diagnostics.to_map(diagnostics)
    }

    if opts[:json] do
      DalaDev.Output.json(payload)
    else
      render_prebuild_errors(prebuild)

      Diagnostics.render(
        Enum.filter(diagnostics, &(&1.severity in [:error, :warn])),
        verbose: DalaDev.Output.verbose?()
      )
    end

    Mix.raise(message)
  end

  defp report_to_deploy_map(nil), do: %{"deployed" => [], "failed" => [], "skipped" => []}
  defp report_to_deploy_map(report), do: DalaDev.Deploy.Report.to_map(report)["deploy"]

  defp report_diags(nil), do: []
  defp report_diags(report), do: report.diagnostics || []

  defp recompute_report(%DalaDev.Deploy.Report{} = report) do
    DalaDev.Deploy.Report.new(report.results,
      preflight: report.preflight,
      build: report.build,
      preflight_overridden: report.preflight_overridden,
      diagnostics: []
    )
  end

  defp summarize(report, restart) do
    deployed = report.deployed
    failed = report.failed
    skipped = report.skipped

    if deployed == [] and failed == [] and skipped == [] do
      DalaDev.Output.warn("No devices found.")
      DalaDev.Output.hint("Run `mix dala.devices` to diagnose connection issues")
    else
      if deployed != [] do
        DalaDev.Output.success("Deployed to #{length(deployed)} device(s)")

        if restart do
          DalaDev.Output.hint("Apps restarted. Run `mix dala.connect` to open IEx.")
        else
          DalaDev.Output.hint("BEAMs pushed. In IEx: nl(MyModule) to hot-load.")
        end
      end

      Enum.each(skipped, fn r ->
        DalaDev.Output.warn("Skipped #{r.name || r.target}: #{r.diagnostic.summary}")
      end)

      if failed != [] do
        DalaDev.Output.error("Failed on #{length(failed)} target(s)")

        Enum.each(failed, fn r ->
          DalaDev.Output.error(
            "  #{r.name || r.target}: #{r.diagnostic.detail || r.diagnostic.summary}"
          )

          Enum.each(List.wrap(r.diagnostic.remediation), &DalaDev.Output.hint/1)
        end)
      end
    end
  end

  defp device_json(d) do
    %{
      "name" => d.name,
      "serial" => d.serial,
      "platform" => to_string(d.platform),
      "status" => to_string(d.status),
      "node" => d.node && to_string(d.node)
    }
  end

  defp skipped_device_json(d) do
    %{
      "name" => d.name,
      "serial" => d.serial,
      "platform" => to_string(d.platform),
      "status" => to_string(d.status),
      "reason" => d.error || to_string(d.status)
    }
  end

  defp usable_target?(%{status: status}), do: status not in [:unauthorized, :offline]
  defp usable_target?(_), do: true

  defp discover_devices(platforms, device_id) do
    hook = Application.get_env(:dala_dev, :deploy_task_hooks, %{})[:discover_devices]

    if is_function(hook, 2) do
      hook.(platforms, device_id)
    else
      android =
        if :android in platforms,
          do: DalaDev.Discovery.Android.list_devices() |> filter_devices(device_id),
          else: []

      ios =
        if :ios in platforms and macos?(),
          do: DalaDev.Discovery.IOS.list_devices() |> filter_devices(device_id),
          else: []

      android ++ ios
    end
  end

  defp filter_devices(devices, nil), do: devices

  defp filter_devices(devices, id),
    do: Enum.filter(devices, &DalaDev.Device.match_id?(&1, id))

  defp explicit_platforms(opts) do
    cond do
      opts[:android] == true and opts[:ios] == true -> [:android, :ios]
      opts[:android] == true -> [:android]
      opts[:ios] == true -> [:ios]
      true -> []
    end
  end

  defp effective_device_id(_opts, platforms, device_id, deploy_all_devices?, native) do
    cond do
      deploy_all_devices? -> nil
      device_id -> device_id
      native and :ios in platforms -> DalaDev.NativeBuild.detect_physical_ios()
      true -> nil
    end
  end

  defp run_prebuild(platforms, _opts) do
    hook = Application.get_env(:dala_dev, :deploy_task_hooks, %{})[:prebuild]

    cond do
      is_function(hook, 1) -> hook.(platforms)
      is_function(hook, 2) -> hook.(platforms, File.cwd!())
      true -> Prebuild.run(platforms: platforms, project_dir: File.cwd!())
    end
    |> normalize_prebuild_result()
  rescue
    e ->
      %{
        ok: false,
        status: :error,
        items: [],
        errors: [
          %{
            platform: nil,
            kind: :exception,
            status: :error,
            message: "Native prebuild crashed: #{Exception.message(e)}",
            detail: nil,
            remediation: ["Run `mix dala.prebuild` manually."],
            path: nil,
            issue: %{kind: :exception}
          }
        ]
      }
  end

  defp normalize_prebuild_result({:ok, report}), do: report
  defp normalize_prebuild_result({:error, report}), do: report
  defp normalize_prebuild_result(report) when is_map(report), do: report

  defp render_prebuild_errors(nil), do: :ok

  defp render_prebuild_errors(report) do
    Enum.each(report[:errors] || [], fn item ->
      DalaDev.Output.error(item[:message] || "Native prebuild failed")

      if is_binary(item[:detail]) and item[:detail] != "" do
        DalaDev.Output.info(item[:detail])
      end

      Enum.each(item[:remediation] || [], &DalaDev.Output.hint/1)
    end)
  end

  defp prebuild_payload(nil),
    do: %{"ok" => true, "status" => "skipped", "items" => [], "errors" => []}

  defp prebuild_payload(report) when is_map(report) do
    %{
      "ok" => report[:ok],
      "status" => to_string(report[:status]),
      "items" => Enum.map(report[:items] || [], &prebuild_item_payload/1),
      "errors" => Enum.map(report[:errors] || [], &prebuild_item_payload/1)
    }
  end

  defp prebuild_item_payload(item) do
    %{
      "platform" => item[:platform] && to_string(item[:platform]),
      "kind" => item[:kind] && to_string(item[:kind]),
      "status" => item[:status] && to_string(item[:status]),
      "message" => item[:message],
      "detail" => item[:detail],
      "remediation" => item[:remediation] || [],
      "path" => item[:path]
    }
  end

  defp run_preflight(platforms, native, _opts) do
    hook = Application.get_env(:dala_dev, :deploy_task_hooks, %{})[:preflight]

    cond do
      is_function(hook, 2) -> hook.(platforms, native)
      is_function(hook, 1) -> hook.(platforms)
      true -> Doctor.preflight(preflight_selection(native), platforms: platforms)
    end
  rescue
    e ->
      [
        Diagnostic.error("deploy.preflight.exception", "Preflight check crashed",
          detail: Exception.message(e),
          remediation: ["Run `mix dala.doctor` manually."]
        )
      ]
  end

  defp preflight_selection(true), do: :deploy_native
  defp preflight_selection(false), do: :deploy

  defp run_mix_deps_get do
    hook = Application.get_env(:dala_dev, :deploy_task_hooks, %{})[:deps_get]

    if is_function(hook, 0) do
      hook.()
    else
      mix = System.find_executable("mix")

      cond do
        is_nil(mix) ->
          {:error,
           Diagnostic.error("deploy.prepare.deps_get", "mix executable not found",
             detail: "Could not locate `mix` on PATH while preparing native deploy.",
             remediation: [
               "Install Elixir and ensure `mix` is on PATH.",
               "Run `mix --version` to verify."
             ]
           )}

        true ->
          {output, code} = System.cmd(mix, ["deps.get"], stderr_to_stdout: true)

          if not DalaDev.Output.json?() and is_binary(output) and output != "" do
            IO.write(output)
          end

          if code == 0 do
            :ok
          else
            detail =
              if is_binary(output) and output != "" do
                String.slice(output, -4000, 4000)
              else
                "mix deps.get exited with status #{code}"
              end

            {:error,
             Diagnostic.error("deploy.prepare.deps_get", "mix deps.get failed",
               detail: detail,
               remediation: [
                 "Run `mix deps.get` manually to inspect the dependency error.",
                 "Fix dependency/network issues, then rerun `mix dala.deploy --native`."
               ],
               data: %{command: "mix deps.get", exit_code: code}
             )}
          end
      end
    end
  rescue
    e ->
      {:error,
       Diagnostic.error("deploy.prepare.deps_get", "mix deps.get could not be executed",
         detail: Exception.message(e),
         remediation: ["Run `mix deps.get` manually to inspect the failure."]
       )}
  end

  defp run_compile do
    if DalaDev.Output.json?() do
      # Avoid corrupting stdout JSON; compile output goes through Mix shell.
      previous = Mix.shell()
      Mix.shell(Mix.Shell.Quiet)

      try do
        Mix.Task.run("compile")
      after
        Mix.shell(previous)
      end
    else
      Mix.Task.run("compile")
    end
  end

  defp build_diags(nil), do: []
  defp build_diags(%{diagnostics: diags}) when is_list(diags), do: diags
  defp build_diags(_), do: []

  defp build_to_map(nil), do: nil
  defp build_to_map(%{__struct__: mod} = build), do: mod.to_map(build)
  defp build_to_map(other), do: other

  defp resolve_platforms(opts) do
    android = opts[:android]
    ios = opts[:ios]

    cond do
      android && ios ->
        [:android, :ios]

      android ->
        [:android]

      ios ->
        if macos?(),
          do: [:ios],
          else:
            (
              DalaDev.Output.warn("--ios is only supported on macOS. Skipping iOS.")
              []
            )

      macos?() ->
        [:android, :ios]

      true ->
        [:android]
    end
  end

  defp macos?, do: match?({:unix, :darwin}, :os.type())

  # Resolve --schedulers / --beam-flags into a combined flags string.
  # When `persist: true` (default for real deploy), saves to dala.exs.
  # Dry-run must pass `persist: false`.
  defp resolve_beam_flags(opts, opts2) do
    persist? = Keyword.get(opts2, :persist, true)
    new_flags = combine_beam_flags(opts[:schedulers], opts[:beam_flags])

    cond do
      new_flags && persist? ->
        save_beam_flags(new_flags)
        DalaDev.Output.info("beam flags: #{new_flags} (saved to dala.exs)")
        new_flags

      new_flags ->
        new_flags

      true ->
        DalaDev.Config.load_dala_config()[:beam_flags]
    end
  end

  defp planned_beam_flags(opts) do
    combine_beam_flags(opts[:schedulers], opts[:beam_flags])
  end

  @doc false
  @spec native_build_opts(keyword(), [atom()], String.t() | nil, boolean()) :: keyword()
  def native_build_opts(opts, platforms, effective_device_id, all_devices?) do
    [
      platforms: platforms,
      device: effective_device_id,
      all_devices: all_devices?,
      ios_profile_uuid: opts[:ios_profile_uuid],
      target: opts[:target]
    ]
  end

  defp validate_target_platform!(nil, _platforms), do: :ok

  defp validate_target_platform!(target, platforms) do
    case DalaDev.Build.Targets.resolve_native_env(
           platform: target_platform_hint(target, platforms),
           target: target,
           android_devices: [],
           ios_devices: [],
           host_arch: DalaDev.Build.Targets.host_arch()
         ) do
      {:ok, env} ->
        if env.platform in platforms do
          :ok
        else
          Mix.raise(
            "--target #{target} conflicts with selected platform(s): #{Enum.join(platforms, ", ")}"
          )
        end

      {:error, reason} ->
        Mix.raise(reason)
    end
  end

  defp target_platform_hint("android-" <> _, _), do: :android
  defp target_platform_hint("ios-" <> _, _), do: :ios
  defp target_platform_hint(_, platforms), do: List.first(platforms) || :android

  @doc false
  @spec combine_beam_flags(pos_integer() | nil, String.t() | nil) :: String.t() | nil
  def combine_beam_flags(schedulers, flags_string) do
    case {schedulers, flags_string} do
      {nil, nil} -> nil
      {n, nil} -> "-S #{n}:#{n}"
      {nil, flags} -> String.trim(flags)
      {n, flags} -> "-S #{n}:#{n} #{String.trim(flags)}"
    end
  end

  # Write or update the beam_flags key in dala.exs.
  @doc false
  def save_beam_flags(flags) do
    config_path = Path.join(File.cwd!(), "dala.exs")

    unless File.exists?(config_path) do
      Mix.raise("dala.exs not found in #{File.cwd!()} — run from your project root")
    end

    content = File.read!(config_path)

    updated =
      if Regex.match?(Regex.compile!("beam_flags:.*$", "m"), content) do
        Regex.replace(
          Regex.compile!("beam_flags:.*$", "m"),
          content,
          "beam_flags: #{inspect(flags)}"
        )
      else
        content <>
          "\n# BEAM VM flags injected at startup (managed by mix dala.deploy --schedulers/--beam-flags)\nconfig :dala_dev, beam_flags: #{inspect(flags)}\n"
      end

    File.write!(config_path, updated)
  end

  @doc false
  def update_beam_flags_in_config(content, flags) do
    if Regex.match?(Regex.compile!("beam_flags:.*$", "m"), content) do
      Regex.replace(
        Regex.compile!("beam_flags:.*$", "m"),
        content,
        "beam_flags: #{inspect(flags)}"
      )
    else
      content <>
        "\n# BEAM VM flags injected at startup (managed by mix dala.deploy --schedulers/--beam-flags)\nconfig :dala_dev, beam_flags: #{inspect(flags)}\n"
    end
  end
end
