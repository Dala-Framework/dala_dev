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
    * `--quiet`                 — suppress non-essential output (errors only)
    * `--verbose`               — include command/build evidence
    * `--json`                  — emit machine-readable JSON summary

  ## Examples

      mix dala.build --android
      mix dala.build --ios --device ABC123
      mix dala.build --android --release --json
  """

  alias DalaDev.{Diagnostic, Diagnostics, Doctor, NativeBuild}

  @switches [
    android: :boolean,
    ios: :boolean,
    release: :boolean,
    device: :string,
    all: :boolean,
    ios_profile_uuid: :string,
    quiet: :boolean,
    verbose: :boolean,
    json: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    {opts, _, _} = DalaDev.CLI.parse(args, switches: @switches)
    DalaDev.CLI.configure_output(opts)

    platforms = resolve_platforms(opts)
    explicit_platforms = explicit_platforms(opts)
    device_id = opts[:device]
    all? = Keyword.get(opts, :all, false)

    preflight = run_preflight(platforms)
    preflight_errors = Enum.filter(preflight, &(&1.severity == :error))

    if preflight_errors != [] do
      emit_failure(preflight, nil, opts, "Native build preflight failed")
    end

    report =
      DalaDev.Output.timed("Building native artifacts", fn ->
        build_report(platforms, explicit_platforms, device_id, all?, opts)
      end)

    payload = %{
      "ok" => report.ok,
      "status" => Atom.to_string(report.status),
      "exit_code" => if(report.ok, do: 0, else: 1),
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

  defp report_to_map(report), do: DalaDev.NativeBuild.Report.to_map(report)

  defp emit_failure(preflight, build, opts, message) do
    payload = %{
      "ok" => false,
      "status" => "error",
      "exit_code" => 1,
      "preflight" => Diagnostics.to_map(preflight || []),
      "build" => build && report_to_map(build),
      "diagnostics" =>
        Diagnostics.to_map((preflight || []) ++ ((build && build.diagnostics) || []))
    }

    if opts[:json] do
      DalaDev.Output.json(payload)
    else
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
        install: false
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
end
