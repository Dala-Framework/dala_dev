defmodule Mix.Tasks.Dala.Build do
  use Mix.Task

  @shortdoc "Build native Dala artifacts without deploying"

  @moduledoc """
  Builds native Android/iOS artifacts using the same structured build pipeline as
  `mix dala.deploy --native`, but does not install on devices or push BEAMs.

  ## Options

    * `--android`               — build Android only
    * `--ios`                   — build iOS only
    * `--release`               — build Android release bundle (AAB)
    * `--device <id>`           — target a specific device/UDID for device-specific builds
    * `--all`                   — build all available iOS targets when applicable
    * `--ios-profile-uuid <id>` — provisioning profile UUID override for physical iOS
    * `--target <env>`          — canonical build environment (android-emulator, android-device, ios-simulator, ios-device)
    * `--quiet`                 — suppress non-essential output (errors only)
    * `--verbose`               — include command/build evidence
    * `--json`                  — emit machine-readable JSON summary

  ## Examples

      mix dala.build --android
      mix dala.build --ios --device ABC123
      mix dala.build --android --release --json
  """

  alias DalaDev.{Diagnostic, Diagnostics, Doctor, NativeBuild, Prebuild}

  @switches [
    android: :boolean,
    ios: :boolean,
    release: :boolean,
    device: :string,
    all: :boolean,
    ios_profile_uuid: :string,
    target: :string,
    quiet: :boolean,
    verbose: :boolean,
    json: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      {opts, _, _} = DalaDev.CLI.parse(args, switches: @switches)
      DalaDev.CLI.configure_output(opts)

      platforms = resolve_platforms(opts)
      explicit_platforms = explicit_platforms(opts)
      device_id = opts[:device]
      all? = Keyword.get(opts, :all, false)

      validate_target_platform!(opts[:target], platforms)
      prebuild = run_prebuild(platforms, opts)

      if prebuild.errors != [] do
        emit_failure(prebuild,
          preflight: [],
          build: nil,
          opts: opts,
          message: "Native prebuild failed"
        )
      end

      preflight = run_preflight(platforms)
      preflight_errors = Enum.filter(preflight, &(&1.severity == :error))

      if preflight_errors != [] do
        emit_failure(prebuild,
          preflight: preflight,
          build: nil,
          opts: opts,
          message: "Native build preflight failed"
        )
      end

      report =
        DalaDev.Output.timed("Building native artifacts", fn ->
          build_report(platforms, explicit_platforms, device_id, all?, opts)
        end)

      payload = %{
        "ok" => report.ok,
        "status" => Atom.to_string(report.status),
        "exit_code" => if(report.ok, do: 0, else: 1),
        "prebuild" => prebuild_payload(prebuild),
        "preflight" => Diagnostics.to_map(preflight),
        "build" => report_to_map(report),
        "diagnostics" => Diagnostics.to_map(preflight ++ report.diagnostics)
      }

      if opts[:json] do
        DalaDev.Output.json(payload)
      else
        unless report.ok do
          Diagnostics.render(Enum.filter(preflight, &(&1.severity in [:error, :warn])),
            verbose: DalaDev.Output.verbose?()
          )
        end
      end

      unless report.ok do
        Mix.raise("Native build failed")
      end

      :ok
    end
  end

  defp report_to_map(report), do: DalaDev.NativeBuild.Report.to_map(report)

  defp emit_failure(prebuild, opts_kw) when is_map(prebuild) and is_list(opts_kw) do
    preflight = Keyword.get(opts_kw, :preflight, [])
    build = Keyword.get(opts_kw, :build)
    opts = Keyword.get(opts_kw, :opts, [])
    message = Keyword.get(opts_kw, :message, "Native build failed")

    payload = %{
      "ok" => false,
      "status" => "error",
      "exit_code" => 1,
      "prebuild" => prebuild_payload(prebuild),
      "preflight" => Diagnostics.to_map(preflight || []),
      "build" => build && report_to_map(build),
      "diagnostics" =>
        Diagnostics.to_map((preflight || []) ++ ((build && build.diagnostics) || []))
    }

    if opts[:json] do
      DalaDev.Output.json(payload)
    else
      render_prebuild_errors(prebuild)

      Diagnostics.render(Enum.filter(preflight || [], &(&1.severity in [:error, :warn])),
        verbose: DalaDev.Output.verbose?()
      )
    end

    Mix.raise(message)
  end

  defp run_preflight(platforms) do
    hook = Application.get_env(:dala_dev, :build_task_hooks, %{})[:preflight]

    cond do
      is_function(hook, 1) -> hook.(platforms)
      true -> Doctor.preflight(:native_build, platforms: platforms)
    end
  rescue
    e ->
      [
        Diagnostic.error("build.preflight.exception", "Preflight check crashed",
          detail: Exception.message(e),
          remediation: ["Run `mix dala.doctor` manually."]
        )
      ]
  end

  defp run_prebuild(platforms, opts) do
    hook = Application.get_env(:dala_dev, :build_task_hooks, %{})[:prebuild]

    cond do
      is_function(hook, 1) -> hook.(platforms)
      is_function(hook, 2) -> hook.(platforms, File.cwd!())
      true -> Prebuild.run(platforms: platforms, project_dir: File.cwd!(), target: opts[:target])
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

  defp render_prebuild_errors(report) do
    Enum.each(report.errors || [], fn item ->
      DalaDev.Output.error(item.message)

      if is_binary(item.detail) and item.detail != "" do
        DalaDev.Output.info(item.detail)
      end

      Enum.each(item.remediation || [], &DalaDev.Output.hint/1)
    end)
  end

  defp prebuild_payload(report) when is_map(report) do
    %{
      "ok" => report.ok,
      "status" => to_string(report.status),
      "items" => Enum.map(report.items || [], &prebuild_item_payload/1),
      "errors" => Enum.map(report.errors || [], &prebuild_item_payload/1)
    }
  end

  defp prebuild_payload(_),
    do: %{"ok" => true, "status" => "skipped", "items" => [], "errors" => []}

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

  defp build_report(platforms, explicit_platforms, device_id, all?, opts) do
    hook = Application.get_env(:dala_dev, :build_task_hooks, %{})[:build]

    if is_function(hook, 1) do
      hook.(%{
        platforms: platforms,
        explicit_platforms: explicit_platforms,
        device: device_id,
        all_devices: all?,
        opts: opts
      })
    else
      NativeBuild.build_all_report(
        platforms: platforms,
        explicit_platforms: explicit_platforms,
        device: device_id,
        all_devices: all?,
        ios_profile_uuid: opts[:ios_profile_uuid],
        release: Keyword.get(opts, :release, false),
        install: false,
        target: opts[:target]
      )
    end
  end

  defp explicit_platforms(opts) do
    cond do
      opts[:android] == true and opts[:ios] == true -> [:android, :ios]
      opts[:android] == true -> [:android]
      opts[:ios] == true -> [:ios]
      true -> []
    end
  end

  defp resolve_platforms(opts) do
    android = opts[:android]
    ios = opts[:ios]
    target = opts[:target]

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

      is_binary(target) and String.starts_with?(target, "android-") ->
        [:android]

      is_binary(target) and String.starts_with?(target, "ios-") ->
        [:ios]

      macos?() ->
        [:android, :ios]

      true ->
        [:android]
    end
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

  defp macos?, do: match?({:unix, :darwin}, :os.type())
end
