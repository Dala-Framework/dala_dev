defmodule Mix.Tasks.Dala.Doctor do
  use Mix.Task

  @shortdoc "Check your environment for common Dala setup issues"

  @moduledoc """
  Checks your environment, project configuration, OTP caches, and connected
  devices, reporting any issues with specific fix instructions.

  Run this first when something isn't working:

      mix dala.doctor

  ## What it checks

    1. **Tools**      — adb, Java, Android SDK/gradlew, xcrun/xcodebuild, Elixir/OTP/Hex
    2. **Project**    — `dala.exs`, `dala_dir`, `elixir_lib`, bundle ID, `.tool-versions`
    3. **Build**      — Elixir deps fetched and project compiled
    4. **OTP Cache**  — Android and iOS runtimes downloaded and structurally valid
    5. **Devices**    — authorized Android devices and booted iOS simulators
    6. **Environment** — host port conflicts and Elixir/OTP version alignment

  ## Options

    * `--json`             — emit a single JSON document on stdout (human progress is suppressed)
    * `--quiet`            — errors only; suppress informational lines and warnings
    * `--verbose`          — include command evidence, output excerpts, and log paths
    * `--section <name>`   — run only the named section (repeatable or comma-separated;
                             case-insensitive; valid names: Tools, Project, Build,
                             OTP Cache, Devices, Environment)

  Every check is reported as a structured diagnostic with a stable id (for
  example `doctor.project.elixir_lib`), `severity`, `summary`, `detail`,
  `remediation`, optional `log_path`, and structured `data`.

  ## Exit status

  Exits `0` when no `error` diagnostic is present (warnings do not fail the
  run) and non-zero otherwise, so it can be used in scripts. In `--json` mode
  the document is emitted before the non-zero exit.
  """

  @impl Mix.Task
  def run(args) do
    if DalaDev.MixTaskHelp.maybe_print_help(args, __MODULE__) do
      :ok
    else
      DalaDev.Doctor.run(args)
    end
  end
end
