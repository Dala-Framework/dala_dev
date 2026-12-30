defmodule DalaDev.Tui.Tasks do
  @moduledoc """
  Mix task definitions for the TUI.

  Provides a categorized list of available `mix dala.*` tasks
  that the user can browse and run from the TUI.
  """

  defstruct [
    :name,
    :module,
    :description,
    :category,
    :args,
    :mode,
    :args_spec,
    :confirm,
    :shell_hint
  ]

  @type arg_spec :: %{
          name: String.t(),
          prompt: String.t(),
          required: boolean(),
          default: String.t() | nil
        }

  @type t :: %__MODULE__{
          name: String.t(),
          module: atom(),
          description: String.t(),
          category: atom(),
          args: [String.t()],
          mode: :inline | :shell_hint,
          args_spec: [arg_spec()],
          confirm: boolean(),
          shell_hint: String.t() | nil
        }

  @doc """
  Returns all available dala_dev Mix tasks, grouped by category.
  """
  @spec list() :: [t()]
  def list do
    [
      task("devices", Mix.Tasks.Dala.Devices, "List discovered Android and iOS devices", :device),
      task(
        "emulators",
        Mix.Tasks.Dala.Emulators,
        "Manage and launch emulators/simulators",
        :device
      ),
      task("deploy", Mix.Tasks.Dala.Deploy, "Deploy builds to connected devices", :deploy,
        confirm: true
      ),
      task("push", Mix.Tasks.Dala.Push, "Hot-push changed BEAM modules", :deploy, confirm: true),
      task("connect", Mix.Tasks.Dala.Connect, "Connect to a running device session", :deploy),
      task("watch", Mix.Tasks.Dala.Watch, "Auto-push BEAMs on file save", :deploy,
        mode: :shell_hint,
        shell_hint: "mix dala.watch (long-running watcher; run in a normal shell)"
      ),
      task("screen", Mix.Tasks.Dala.Screen, "Capture screenshots, record video", :device),
      task(
        "doctor",
        Mix.Tasks.Dala.Doctor,
        "Diagnose setup and configuration issues",
        :diagnostics
      ),
      task(
        "install",
        Mix.Tasks.Dala.Install,
        "First-run setup: OTP runtime, icons, dala.exs",
        :setup,
        confirm: true
      ),
      task("enable", Mix.Tasks.Dala.Enable, "Enable optional Dala features", :setup,
        args_spec: [arg("feature", "Feature name (e.g. camera)", true)]
      ),
      task("icon", Mix.Tasks.Dala.Icon, "Regenerate app icons from source image", :setup),
      task("provision", Mix.Tasks.Dala.Provision, "Handle iOS provisioning profiles", :setup),
      task("release", Mix.Tasks.Dala.Release, "Build signed iOS .ipa", :release, confirm: true),
      task(
        "release.android",
        Mix.Tasks.Dala.Release.Android,
        "Build signed Android .aab",
        :release,
        confirm: true
      ),
      task("publish", Mix.Tasks.Dala.Publish, "Upload .ipa to App Store / TestFlight", :release,
        confirm: true
      ),
      task(
        "publish.android",
        Mix.Tasks.Dala.Publish.Android,
        "Upload .aab to Google Play Console",
        :release,
        confirm: true
      ),
      task("server", Mix.Tasks.Dala.Server, "Start dev dashboard (Phoenix, :4040)", :dev,
        mode: :shell_hint,
        shell_hint: "mix dala.server (long-running server; run in a normal shell)"
      ),
      task("web", Mix.Tasks.Dala.Web, "Start comprehensive web UI", :dev,
        mode: :shell_hint,
        shell_hint: "mix dala.web (long-running server; run in a normal shell)"
      ),
      task("debug", Mix.Tasks.Dala.Debug, "Interactive debugging for dala nodes", :dev,
        mode: :shell_hint,
        shell_hint: "mix dala.debug (interactive; run in a normal shell)"
      ),
      task("observer", Mix.Tasks.Dala.Observer, "Web-based Observer for remote nodes", :dev,
        mode: :shell_hint,
        shell_hint: "mix dala.observer (interactive/long-running; run in a normal shell)"
      ),
      task("logs", Mix.Tasks.Dala.Logs, "Collect and stream logs from devices", :dev),
      task("trace", Mix.Tasks.Dala.Trace, "Distributed tracing for dala clusters", :dev),
      task("bench", Mix.Tasks.Dala.Bench, "Run performance benchmarks", :dev,
        mode: :shell_hint,
        shell_hint: "mix dala.bench (may be long-running; run in a normal shell)"
      ),
      task("cache", Mix.Tasks.Dala.Cache, "Show or clear machine-wide caches", :diagnostics),
      task("routes", Mix.Tasks.Dala.Routes, "Validate navigation destinations", :diagnostics),
      task("push_file", Mix.Tasks.Dala.PushFile, "Push file or directory to devices", :file,
        args_spec: [
          arg("local_path", "Local file/directory path", true),
          arg("remote_path", "Remote destination path", false)
        ]
      ),
      task("pull_file", Mix.Tasks.Dala.PullFile, "Pull file or directory from device", :file,
        args_spec: [
          arg("remote_path", "Remote path on device", true),
          arg("local_path", "Local destination path", false)
        ]
      ),
      task("sync", Mix.Tasks.Dala.Sync, "Sync local directory with device", :file,
        args_spec: [
          arg("local_path", "Local directory path", true),
          arg("remote_path", "Remote directory path", true)
        ],
        confirm: true
      ),
      task("file_ls", Mix.Tasks.Dala.FileLs, "List files on connected device", :file,
        args_spec: [arg("remote_path", "Remote path to list (default .)", false)]
      )
    ]
  end

  defp task(name, module, description, category, opts \\ []) do
    %__MODULE__{
      name: name,
      module: module,
      description: description,
      category: category,
      args: [],
      mode: Keyword.get(opts, :mode, :inline),
      args_spec: Keyword.get(opts, :args_spec, []),
      confirm: Keyword.get(opts, :confirm, false),
      shell_hint: Keyword.get(opts, :shell_hint)
    }
  end

  defp arg(name, prompt, required, default \\ nil) do
    %{name: name, prompt: prompt, required: required, default: default}
  end

  @doc """
  Returns tasks filtered by category.
  """
  @spec by_category(atom()) :: [t()]
  def by_category(category) do
    Enum.filter(list(), &(&1.category == category))
  end

  @doc """
  Returns all task categories with their labels.
  """
  @spec categories() :: [{atom(), String.t()}]
  def categories do
    [
      {:device, "Devices"},
      {:deploy, "Deploy"},
      {:setup, "Setup"},
      {:release, "Release"},
      {:dev, "Development"},
      {:diagnostics, "Diagnostics"},
      {:file, "File Transfer"}
    ]
  end

  @doc """
  Returns the category label.
  """
  @spec category_label(atom()) :: String.t()
  def category_label(category) do
    case category do
      :device -> "Devices"
      :deploy -> "Deploy"
      :setup -> "Setup"
      :release -> "Release"
      :dev -> "Development"
      :diagnostics -> "Diagnostics"
      :file -> "File Transfer"
      _ -> Atom.to_string(category)
    end
  end

  @doc "Human command preview for a task and args."
  @spec command_preview(t(), [String.t()]) :: String.t()
  def command_preview(%__MODULE__{name: name}, args \\ []) do
    Enum.join(["mix", "dala.#{name}" | args], " ")
  end
end
