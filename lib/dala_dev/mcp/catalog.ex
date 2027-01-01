defmodule DalaDev.MCP.Catalog do
  @moduledoc """
  MCP tool catalog for DalaDev command and runtime capabilities.
  """

  alias DalaDev.MCP.Tool

  @spec tools() :: [Tool.t()]
  def tools do
    command_tools() ++ runtime_tools() ++ job_tools()
  end

  @spec command_tools() :: [Tool.t()]
  def command_tools do
    [
      tool(
        "dala_devices",
        "List connected Android and iOS devices.",
        "devices",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &cmd_devices/1
      ),
      tool(
        "dala_deploy",
        "Build and deploy BEAMs (and optionally native binaries) to connected devices.",
        "deploy",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            native: %{type: "boolean", description: "Build native binaries before pushing BEAMs"},
            restart: %{type: "boolean", description: "Restart app after deploy (default true)"},
            android: %{type: "boolean"},
            ios: %{type: "boolean"},
            device: %{type: "string", description: "Target device ID"},
            all: %{type: "boolean", description: "Target all connected devices"},
            ios_profile_uuid: %{type: "string"},
            schedulers: %{type: "integer"},
            beam_flags: %{type: "string"},
            dry_run: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_deploy/1
      ),
      tool(
        "dala_build",
        "Build native Dala artifacts without deploying.",
        "build",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            android: %{type: "boolean"},
            ios: %{type: "boolean"},
            all: %{type: "boolean"},
            device: %{type: "string"},
            abis: %{type: "string", description: "Comma-separated Android ABIs"},
            dry_run: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_build/1
      ),
      tool(
        "dala_prebuild",
        "Prebuild missing native Dala artifacts (Android Rust libs).",
        "prebuild",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            android: %{type: "boolean"},
            ios: %{type: "boolean"},
            abis: %{type: "string", description: "Comma-separated Android ABIs"}
          },
          additionalProperties: false
        },
        &cmd_prebuild/1
      ),
      tool(
        "dala_push",
        "Hot-push changed BEAM modules to running devices via Erlang distribution.",
        "push",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            all: %{type: "boolean"},
            android: %{type: "boolean"},
            ios: %{type: "boolean"},
            dry_run: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_push/1
      ),
      tool(
        "dala_connect",
        "Discover devices, tunnel, restart/connect runtime nodes, and return connection results (no interactive IEx).",
        "connect",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            timeout: %{type: "integer", description: "Seconds to wait per node (default 25)"},
            name: %{type: "string", description: "Local node name"},
            cookie: %{type: "string", description: "Erlang cookie"}
          },
          additionalProperties: false
        },
        &cmd_connect/1
      ),
      tool(
        "dala_watch",
        "Start watch mode to auto-push changed BEAMs on file save.",
        "watch",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            all: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_watch/1
      ),
      tool(
        "dala_watch_stop",
        "Stop a running watch session.",
        "watch_stop",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &cmd_watch_stop/1
      ),
      tool(
        "dala_emulators",
        "List/manage/launch emulators and simulators.",
        "emulators",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "list|start|stop|status (default list)"},
            platform: %{type: "string", description: "android|ios"},
            name: %{type: "string", description: "Emulator/simulator name or id"},
            recipe: %{type: "string"},
            emulator_args: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_emulators/1
      ),
      tool(
        "dala_screen",
        "Capture screenshots, record video, or manage screenshot baselines on devices.",
        "screen",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            action: %{
              type: "string",
              description: "screenshot|record|baseline|compare (default screenshot)"
            },
            device: %{type: "string"},
            output: %{type: "string"},
            baseline: %{type: "string"},
            compare: %{type: "string"},
            duration: %{type: "integer"}
          },
          additionalProperties: false
        },
        &cmd_screen/1
      ),
      tool(
        "dala_logs",
        "Collect or stream logs from devices/cluster nodes.",
        "logs",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            platform: %{type: "string"},
            follow: %{type: "boolean"},
            lines: %{type: "integer"},
            filter: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_logs/1
      ),
      tool(
        "dala_debug",
        "Run remote debug inspection actions against a Dala node.",
        "debug",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string", description: "Target node name"},
            device: %{type: "string"},
            action: %{type: "string", description: "info|processes|memory|supervision|eval|trace"},
            expression: %{type: "string"},
            module: %{type: "string"},
            function: %{type: "string"},
            args: %{type: "array", items: %{}},
            timeout_ms: %{type: "integer"}
          },
          additionalProperties: false
        },
        &cmd_debug/1
      ),
      tool(
        "dala_observer",
        "Start or query web observer for remote node monitoring.",
        "observer",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string"},
            action: %{type: "string", description: "start|status|system|processes|ets"}
          },
          additionalProperties: false
        },
        &cmd_observer/1
      ),
      tool(
        "dala_trace",
        "Run distributed tracing for Dala clusters.",
        "trace",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string"},
            module: %{type: "string"},
            function: %{type: "string"},
            duration: %{type: "integer"},
            max_events: %{type: "integer"}
          },
          additionalProperties: false
        },
        &cmd_trace/1
      ),
      tool(
        "dala_bench",
        "Run performance benchmarks on Dala nodes.",
        "bench",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string"},
            device: %{type: "string"},
            profile: %{type: "string"},
            duration: %{type: "integer"}
          },
          additionalProperties: false
        },
        &cmd_bench/1
      ),
      tool(
        "dala_shell",
        "Run a command inside the app sandbox on a device, or return shell command info.",
        "shell",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            exec: %{type: "string", description: "One-shot command to run in app sandbox"},
            platform: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_shell/1
      ),
      tool(
        "dala_port",
        "Show Dala port map per device and detect/kill host-side port squatters.",
        "port",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            kill: %{type: "boolean", description: "Kill host-side squatter PIDs"}
          },
          additionalProperties: false
        },
        &cmd_port/1
      ),
      tool(
        "dala_reset",
        "Force-stop Dala app processes on devices; optionally wipe app data.",
        "reset",
        :sync,
        :confirm,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            platform: %{type: "string"},
            data: %{type: "boolean", description: "Wipe app data (destructive)"},
            confirm: %{type: "boolean", description: "Required for destructive reset actions"}
          },
          additionalProperties: false
        },
        &cmd_reset/1
      ),
      tool(
        "dala_link",
        "Open a URL/deep link on connected devices.",
        "link",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            url: %{type: "string"},
            device: %{type: "string"},
            platform: %{type: "string"}
          },
          required: ["url"],
          additionalProperties: false
        },
        &cmd_link/1
      ),
      tool(
        "dala_clipboard",
        "Read or set the device clipboard (iOS Simulator).",
        "clipboard",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "get|set"},
            text: %{type: "string"},
            device: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_clipboard/1
      ),
      tool(
        "dala_location",
        "Spoof device location on emulators/simulators.",
        "location",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "set|clear"},
            lat: %{type: "number"},
            lng: %{type: "number"},
            device: %{type: "string"},
            platform: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_location/1
      ),
      tool(
        "dala_push_file",
        "Push a file or directory to connected devices.",
        "push_file",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            local: %{type: "string"},
            remote: %{type: "string"},
            device: %{type: "string"},
            platform: %{type: "string"},
            on_conflict: %{type: "string", description: "overwrite|skip|rename"}
          },
          required: ["local"],
          additionalProperties: false
        },
        &cmd_push_file/1
      ),
      tool(
        "dala_pull_file",
        "Pull a file or directory from a connected device.",
        "pull_file",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            remote: %{type: "string"},
            local: %{type: "string"},
            device: %{type: "string"},
            platform: %{type: "string"},
            on_conflict: %{type: "string", description: "overwrite|skip|rename"}
          },
          required: ["remote"],
          additionalProperties: false
        },
        &cmd_pull_file/1
      ),
      tool(
        "dala_sync",
        "Sync a local directory with a device directory.",
        "sync",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            local: %{type: "string"},
            remote: %{type: "string"},
            device: %{type: "string"},
            platform: %{type: "string"},
            direction: %{type: "string", description: "push|pull|both"},
            delete: %{type: "boolean"}
          },
          required: ["local", "remote"],
          additionalProperties: false
        },
        &cmd_sync/1
      ),
      tool(
        "dala_file_ls",
        "List files in a directory on a connected device.",
        "file_ls",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            path: %{type: "string"},
            device: %{type: "string"},
            platform: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_file_ls/1
      ),
      tool(
        "dala_install",
        "Run first-time Dala project setup (OTP runtime, icons, dala.exs).",
        "install",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &cmd_install/1
      ),
      tool(
        "dala_doctor",
        "Diagnose Dala development setup and configuration.",
        "doctor",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            section: %{type: "string", description: "Optional section name"}
          },
          additionalProperties: false
        },
        &cmd_doctor/1
      ),
      tool(
        "dala_provision",
        "Manage iOS provisioning profiles/certificates (side-effectful).",
        "provision",
        :sync,
        :confirm,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "status|list|setup"},
            apple_id: %{type: "string"},
            team_id: %{type: "string"},
            confirm: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_provision/1
      ),
      tool(
        "dala_release",
        "Build a signed iOS .ipa for App Store/TestFlight.",
        "release",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            profile_uuid: %{type: "string"},
            dry_run: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_release/1
      ),
      tool(
        "dala_release_android",
        "Build a signed Android .aab for Google Play.",
        "release.android",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            dry_run: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_release_android/1
      ),
      tool(
        "dala_publish",
        "Upload iOS .ipa to App Store Connect/TestFlight (destructive upload).",
        "publish",
        :job,
        :confirm,
        %{
          type: "object",
          properties: %{
            ipa: %{type: "string"},
            api_key: %{type: "string"},
            api_issuer: %{type: "string"},
            confirm: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_publish/1
      ),
      tool(
        "dala_publish_android",
        "Upload Android .aab to Google Play (destructive upload).",
        "publish.android",
        :job,
        :confirm,
        %{
          type: "object",
          properties: %{
            aab: %{type: "string"},
            track: %{type: "string"},
            confirm: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_publish_android/1
      ),
      tool(
        "dala_icon",
        "Regenerate app icons from a source image.",
        "icon",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            source: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_icon/1
      ),
      tool(
        "dala_cache",
        "Show or clear DalaDev caches.",
        "cache",
        :sync,
        :confirm,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "show|clean|clear"},
            confirm: %{type: "boolean", description: "Required for clean/clear"}
          },
          additionalProperties: false
        },
        &cmd_cache/1
      ),
      tool(
        "dala_routes",
        "Validate navigation destinations across the codebase.",
        "routes",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            strict: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_routes/1
      ),
      tool(
        "dala_gen_live_screen",
        "Generate a LiveView + Dala.Screen pair.",
        "gen.live_screen",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            name: %{type: "string"}
          },
          required: ["name"],
          additionalProperties: false
        },
        &cmd_gen_live_screen/1
      ),
      tool(
        "dala_server",
        "Start Dala dev dashboard server (localhost).",
        "server",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            port: %{type: "integer"},
            open: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_server/1
      ),
      tool(
        "dala_web",
        "Start Dala web UI server.",
        "web",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            port: %{type: "integer"},
            open: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_web/1
      ),
      tool(
        "dala_enable",
        "Enable optional Dala features (camera, photo_library, etc.).",
        "enable",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            feature: %{type: "string", description: "Feature name to enable"},
            list: %{type: "boolean", description: "List available features"}
          },
          additionalProperties: false
        },
        &cmd_enable/1
      ),
      tool(
        "dala_otp",
        "Manage OTP runtime packages (status/import/build/clear).",
        "otp",
        :sync,
        :confirm,
        %{
          type: "object",
          properties: %{
            action: %{type: "string", description: "status|import|build|clear"},
            platform: %{type: "string"},
            confirm: %{type: "boolean", description: "Required for clear"}
          },
          additionalProperties: false
        },
        &cmd_otp/1
      ),
      tool(
        "dala_mcp",
        "Start MCP server for AI agents (stdio).",
        "mcp",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &cmd_mcp/1
      ),
      tool(
        "dala_env",
        "Return a machine-readable snapshot of the dev environment.",
        "env",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &cmd_env/1
      ),
      tool(
        "dala_battery_bench_android",
        "Run Android battery benchmark.",
        "battery_bench_android",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            duration: %{type: "integer", description: "Duration in seconds"},
            no_build: %{type: "boolean"}
          },
          additionalProperties: false
        },
        &cmd_battery_bench_android/1
      ),
      tool(
        "dala_battery_bench_ios",
        "Run iOS battery benchmark.",
        "battery_bench_ios",
        :job,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            duration: %{type: "integer", description: "Duration in seconds"},
            no_build: %{type: "boolean"},
            wifi_ip: %{type: "string"}
          },
          additionalProperties: false
        },
        &cmd_battery_bench_ios/1
      )
    ]
  end

  @spec runtime_tools() :: [Tool.t()]
  def runtime_tools do
    [
      tool(
        "dala_node_connect",
        "Connect to Dala runtime nodes (non-interactive) and return connected node info.",
        "node.connect",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            device: %{type: "string"},
            timeout: %{type: "integer", description: "Seconds to wait per node"},
            cookie: %{type: "string"},
            name: %{type: "string", description: "Local node name"}
          },
          additionalProperties: false
        },
        &node_connect/1
      ),
      tool(
        "dala_node_status",
        "Report Erlang distribution/node status for the local MCP session.",
        "node.status",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &node_status/1
      ),
      tool(
        "dala_node_rpc",
        "Call an explicit MFA on a connected node with bounded timeout.",
        "node.rpc",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string"},
            module: %{type: "string"},
            function: %{type: "string"},
            args: %{type: "array", items: %{}},
            timeout_ms: %{type: "integer"}
          },
          required: ["node", "module", "function"],
          additionalProperties: false
        },
        &node_rpc/1
      ),
      tool(
        "dala_node_eval",
        "Evaluate a bounded RPC expression on a connected node (safe helper, explicit target).",
        "node.eval",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{
            node: %{type: "string"},
            expression: %{type: "string"},
            timeout_ms: %{type: "integer"}
          },
          required: ["node", "expression"],
          additionalProperties: false
        },
        &node_eval/1
      ),
      tool(
        "dala_test_screen",
        "Get current Dala screen on a connected node via Dala.Test.screen/1.",
        "test.screen",
        :sync,
        :normal,
        node_tool_schema(),
        &test_screen/1
      ),
      tool(
        "dala_test_assigns",
        "Get current Dala assigns on a connected node via Dala.Test.assigns/1.",
        "test.assigns",
        :sync,
        :normal,
        node_tool_schema(),
        &test_assigns/1
      ),
      tool(
        "dala_test_tree",
        "Get Dala render tree on a connected node via Dala.Test.tree/1.",
        "test.tree",
        :sync,
        :normal,
        node_tool_schema(),
        &test_tree/1
      ),
      tool(
        "dala_test_find",
        "Find UI nodes by text on a connected node via Dala.Test.find/2.",
        "test.find",
        :sync,
        :normal,
        node_tool_schema(%{text: %{type: "string"}}, ["text"]),
        &test_find/1
      ),
      tool(
        "dala_test_tap",
        "Tap a Dala element by tag on a connected node via Dala.Test.tap/2.",
        "test.tap",
        :sync,
        :normal,
        node_tool_schema(%{tag: %{type: "string", description: "Tag atom/name"}}, ["tag"]),
        &test_tap/1
      ),
      tool(
        "dala_test_back",
        "Trigger back action on a connected node via Dala.Test.back/1.",
        "test.back",
        :sync,
        :normal,
        node_tool_schema(),
        &test_back/1
      ),
      tool(
        "dala_test_navigate",
        "Navigate to a screen on a connected node via Dala.Test.navigate/3.",
        "test.navigate",
        :sync,
        :normal,
        node_tool_schema(%{screen: %{type: "string"}, args: %{type: "object"}}, ["screen"]),
        &test_navigate/1
      ),
      tool(
        "dala_test_send_message",
        "Send a message to a Dala screen process via Dala.Test.send_message/2.",
        "test.send_message",
        :sync,
        :normal,
        node_tool_schema(
          %{
            message: %{
              type: "object",
              description:
                "Tagged message map, e.g. {\"type\":\"permission\",\"name\":\"camera\",\"result\":\"granted\"}"
            }
          },
          ["message"]
        ),
        &test_send_message/1
      )
    ]
  end

  @spec job_tools() :: [Tool.t()]
  def job_tools do
    [
      tool(
        "dala_job_status",
        "Get status for a background Dala MCP job.",
        "job.status",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{job_id: %{type: "string"}},
          required: ["job_id"],
          additionalProperties: false
        },
        &job_status/1
      ),
      tool(
        "dala_job_output",
        "Get output/result for a background Dala MCP job.",
        "job.output",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{job_id: %{type: "string"}},
          required: ["job_id"],
          additionalProperties: false
        },
        &job_output/1
      ),
      tool(
        "dala_job_cancel",
        "Cancel a background Dala MCP job.",
        "job.cancel",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{job_id: %{type: "string"}},
          required: ["job_id"],
          additionalProperties: false
        },
        &job_cancel/1
      ),
      tool(
        "dala_job_list",
        "List background Dala MCP jobs.",
        "job.list",
        :sync,
        :normal,
        %{
          type: "object",
          properties: %{},
          additionalProperties: false
        },
        &job_list/1
      )
    ]
  end

  defp tool(name, description, command, mode, safety, schema, handler) do
    %Tool{
      name: name,
      description: description,
      command: command,
      mode: mode,
      safety: safety,
      input_schema: schema,
      handler: handler,
      group: group_for(command)
    }
  end

  defp group_for("test." <> _), do: :runtime_test
  defp group_for("node." <> _), do: :runtime
  defp group_for("job." <> _), do: :jobs
  defp group_for(_), do: :command

  defp node_tool_schema(extra \\ %{}, required_extra \\ []) do
    %{
      type: "object",
      properties:
        Map.merge(
          %{
            node: %{type: "string", description: "Target connected node name"},
            timeout_ms: %{type: "integer"}
          },
          extra
        ),
      required: ["node" | required_extra],
      additionalProperties: false
    }
  end

  # ---- Job handlers ----

  defp job_status(%{"job_id" => id}) do
    case DalaDev.MCP.Jobs.status(id) do
      {:ok, job} ->
        {:ok, job}

      {:error, :not_found} ->
        {:error,
         DalaDev.MCP.Result.error("Job not found", id: "mcp.job.not_found", data: %{job_id: id})}
    end
  end

  defp job_status(_),
    do: {:error, DalaDev.MCP.Result.error("job_id is required", id: "mcp.input.invalid")}

  defp job_output(%{"job_id" => id}) do
    case DalaDev.MCP.Jobs.output(id) do
      {:ok, job} ->
        {:ok, job}

      {:error, :not_found} ->
        {:error,
         DalaDev.MCP.Result.error("Job not found", id: "mcp.job.not_found", data: %{job_id: id})}
    end
  end

  defp job_output(_),
    do: {:error, DalaDev.MCP.Result.error("job_id is required", id: "mcp.input.invalid")}

  defp job_cancel(%{"job_id" => id}) do
    case DalaDev.MCP.Jobs.cancel(id) do
      {:ok, job} ->
        {:ok, job}

      {:error, :not_found} ->
        {:error,
         DalaDev.MCP.Result.error("Job not found", id: "mcp.job.not_found", data: %{job_id: id})}
    end
  end

  defp job_cancel(_),
    do: {:error, DalaDev.MCP.Result.error("job_id is required", id: "mcp.input.invalid")}

  defp job_list(_args), do: {:ok, %{"jobs" => DalaDev.MCP.Jobs.list()}}

  # ---- Runtime handlers ----

  defp node_connect(args) do
    cookie = args |> Map.get("cookie", "dala_secret") |> to_string() |> String.to_atom()
    timeout = (Map.get(args, "timeout") || 25) * 1000
    name = args |> Map.get("name", "dala_dev_mcp@127.0.0.1") |> to_string()
    device = Map.get(args, "device")
    local_name = String.to_atom(name)

    unless Node.alive?() do
      case Node.start(local_name, :longnames) do
        {:ok, _} -> Node.set_cookie(cookie)
        {:error, {:already_started, _}} -> Node.set_cookie(cookie)
        _ -> :ok
      end
    end

    report =
      DalaDev.Connector.connect_all_report(
        cookie: cookie,
        device: device,
        timeout_ms: timeout,
        name: local_name
      )

    {:ok, DalaDev.MCP.Result.normalize(DalaDev.Connect.Report.to_map(report))}
  rescue
    e -> {:error, DalaDev.MCP.Result.error(Exception.message(e), id: "mcp.node.connect_failed")}
  end

  defp node_status(_args) do
    {:ok,
     %{
       "node" => if(Node.alive?(), do: Atom.to_string(Node.self()), else: nil),
       "alive" => Node.alive?(),
       "cookie" => if(Node.alive?(), do: Atom.to_string(Node.get_cookie()), else: nil),
       "connected_nodes" => Enum.map(Node.list(), &Atom.to_string/1)
     }}
  end

  defp node_rpc(args) do
    with {:ok, node} <- fetch_node(args),
         {:ok, mod} <- fetch_atom(args, "module"),
         {:ok, fun} <- fetch_atom(args, "function") do
      argv = Map.get(args, "args", [])
      timeout = Map.get(args, "timeout_ms", 5000)
      rpc_call(node, mod, fun, argv, timeout)
    end
  end

  defp node_eval(args) do
    with {:ok, node} <- fetch_node(args),
         {:ok, expr} <- fetch_string(args, "expression") do
      timeout = Map.get(args, "timeout_ms", 5000)
      # Bounded eval via :rpc.call to Code.eval_string on target node.
      rpc_call(node, Code, :eval_string, [expr], timeout)
    end
  end

  defp test_screen(args), do: test_call(args, :screen, [])
  defp test_assigns(args), do: test_call(args, :assigns, [])
  defp test_tree(args), do: test_call(args, :tree, [])

  defp test_find(args) do
    with {:ok, text} <- fetch_string(args, "text") do
      test_call(args, :find, [text])
    end
  end

  defp test_tap(args) do
    with {:ok, tag} <- fetch_string(args, "tag") do
      test_call(args, :tap, [safe_tag(tag)])
    end
  end

  defp test_back(args), do: test_call(args, :back, [])

  defp test_navigate(args) do
    with {:ok, screen} <- fetch_string(args, "screen") do
      nav_args = Map.get(args, "args", %{})
      test_call(args, :navigate, [Module.concat([screen]), nav_args])
    end
  end

  defp test_send_message(args) do
    message = Map.get(args, "message")

    if is_map(message) do
      test_call(args, :send_message, [decode_message(message)])
    else
      {:error, DalaDev.MCP.Result.error("message object is required", id: "mcp.input.invalid")}
    end
  end

  defp test_call(args, fun, extra_args) do
    with {:ok, node} <- fetch_node(args) do
      timeout = Map.get(args, "timeout_ms", 5000)

      case rpc_call_raw(node, Dala.Test, fun, [node | extra_args], timeout) do
        {:ok, value} ->
          {:ok,
           %{
             "node" => Atom.to_string(node),
             "function" => Atom.to_string(fun),
             "result" => DalaDev.MCP.Result.normalize(value)
           }}

        {:error, {:badrpc, {:EXIT, {:undef, _}}}} ->
          {:error,
           DalaDev.MCP.Result.error("Dala.Test.#{fun} is unavailable on target node",
             id: "mcp.runtime.unavailable",
             remediation: [
               "Ensure the Dala app is running on the target node and includes Dala.Test"
             ],
             data: %{node: Atom.to_string(node), function: Atom.to_string(fun)}
           )}

        {:error, reason} ->
          {:error,
           DalaDev.MCP.Result.error(reason,
             id: "mcp.runtime.call_failed",
             data: %{node: Atom.to_string(node), function: Atom.to_string(fun)}
           )}
      end
    end
  end

  defp rpc_call(node, mod, fun, args, timeout) do
    case rpc_call_raw(node, mod, fun, args, timeout) do
      {:ok, value} ->
        {:ok,
         %{
           "node" => Atom.to_string(node),
           "module" => inspect(mod),
           "function" => Atom.to_string(fun),
           "result" => DalaDev.MCP.Result.normalize(value)
         }}

      {:error, reason} ->
        {:error,
         DalaDev.MCP.Result.error(reason,
           id: "mcp.rpc.failed",
           data: %{
             node: Atom.to_string(node),
             module: inspect(mod),
             function: Atom.to_string(fun)
           }
         )}
    end
  end

  defp rpc_call_raw(node, mod, fun, args, timeout) do
    ensure_distribution!()

    case :rpc.call(node, mod, fun, args, timeout) do
      {:badrpc, reason} -> {:error, {:badrpc, reason}}
      value -> {:ok, value}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp ensure_distribution! do
    unless Node.alive?() do
      _ = Node.start(:"dala_dev_mcp@127.0.0.1", :longnames)
    end

    :ok
  end

  defp fetch_node(args) do
    case Map.get(args, "node") do
      node when is_binary(node) and node != "" -> {:ok, String.to_atom(node)}
      _ -> {:error, DalaDev.MCP.Result.error("node is required", id: "mcp.input.invalid")}
    end
  end

  defp fetch_atom(args, key) do
    case Map.get(args, key) do
      value when is_binary(value) and value != "" ->
        {:ok, module_or_atom(value)}

      _ ->
        {:error, DalaDev.MCP.Result.error("#{key} is required", id: "mcp.input.invalid")}
    end
  end

  defp fetch_string(args, key) do
    case Map.get(args, key) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _ -> {:error, DalaDev.MCP.Result.error("#{key} is required", id: "mcp.input.invalid")}
    end
  end

  defp module_or_atom(value) do
    if String.contains?(value, ".") do
      Module.concat([value])
    else
      String.to_existing_atom(value)
    end
  rescue
    _ -> String.to_atom(value)
  end

  defp safe_tag(tag) do
    String.to_existing_atom(tag)
  rescue
    _ -> tag
  end

  defp decode_message(%{"type" => "permission", "name" => name, "result" => result}) do
    {:permission, safe_tag(name), safe_tag(result)}
  end

  defp decode_message(%{"type" => "camera", "kind" => kind} = msg) do
    {:camera, safe_tag(kind), Map.drop(msg, ["type", "kind"]) |> atomize_simple()}
  end

  defp decode_message(%{"type" => "location"} = msg) do
    {:location, atomize_simple(Map.drop(msg, ["type"]))}
  end

  defp decode_message(msg) when is_map(msg) do
    # Generic fallback: convert to tagged tuple when "type" exists.
    case Map.pop(msg, "type") do
      {nil, _} -> atomize_simple(msg)
      {type, rest} -> {safe_tag(type), atomize_simple(rest)}
    end
  end

  defp atomize_simple(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {safe_key(k), atomize_simple(v)} end)
  end

  defp atomize_simple(list) when is_list(list), do: Enum.map(list, &atomize_simple/1)
  defp atomize_simple(v), do: v

  defp safe_key(k) when is_binary(k) do
    String.to_existing_atom(k)
  rescue
    _ -> k
  end

  defp safe_key(k), do: k

  # ---- Command handlers ----

  defp cmd_devices(_args) do
    android = safe_list(fn -> DalaDev.Discovery.Android.list_devices() end)
    ios = safe_list(fn -> DalaDev.Discovery.IOS.list_devices() end)
    devices = android ++ ios
    {:ok, %{"devices" => Enum.map(devices, &device_map/1), "count" => length(devices)}}
  end

  defp cmd_deploy(args) do
    argv = []
    argv = flag(argv, "--native", truthy?(args["native"]))
    argv = flag(argv, "--no-restart", args["restart"] == false)
    argv = flag(argv, "--android", truthy?(args["android"]))
    argv = flag(argv, "--ios", truthy?(args["ios"]))
    argv = flag(argv, "--all", truthy?(args["all"]))
    argv = flag(argv, "--dry-run", truthy?(args["dry_run"]))
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--ios-profile-uuid", args["ios_profile_uuid"])
    argv = opt(argv, "--beam-flags", args["beam_flags"])
    argv = int_opt(argv, "--schedulers", args["schedulers"])
    run_mix_task("dala.deploy", argv)
  end

  defp cmd_build(args) do
    argv = []
    argv = flag(argv, "--android", truthy?(args["android"]))
    argv = flag(argv, "--ios", truthy?(args["ios"]))
    argv = flag(argv, "--all", truthy?(args["all"]))
    argv = flag(argv, "--dry-run", truthy?(args["dry_run"]))
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--abis", args["abis"])
    run_mix_task("dala.build", argv)
  end

  defp cmd_prebuild(args) do
    argv = []
    argv = flag(argv, "--android", truthy?(args["android"]))
    argv = flag(argv, "--ios", truthy?(args["ios"]))
    argv = opt(argv, "--abis", args["abis"])
    run_mix_task("dala.prebuild", argv)
  end

  defp cmd_push(args) do
    argv = []
    argv = flag(argv, "--all", truthy?(args["all"]))
    argv = flag(argv, "--android", truthy?(args["android"]))
    argv = flag(argv, "--ios", truthy?(args["ios"]))
    argv = flag(argv, "--dry-run", truthy?(args["dry_run"]))
    argv = opt(argv, "--device", args["device"])
    run_mix_task("dala.push", argv)
  end

  defp cmd_connect(args) do
    argv = ["--no-iex"]
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--name", args["name"])
    argv = opt(argv, "--cookie", args["cookie"])
    argv = int_opt(argv, "--timeout", args["timeout"])
    run_mix_task("dala.connect", argv)
  end

  defp cmd_watch(args) do
    argv = []
    argv = flag(argv, "--all", truthy?(args["all"]))
    argv = opt(argv, "--device", args["device"])
    run_mix_task("dala.watch", argv)
  end

  defp cmd_watch_stop(_args), do: run_mix_task("dala.watch_stop", [])

  defp cmd_emulators(args) do
    argv = []
    argv = opt(argv, "--platform", args["platform"])
    argv = opt(argv, "--name", args["name"])
    argv = opt(argv, "--recipe", args["recipe"])
    argv = opt(argv, "--emulator_args", args["emulator_args"])
    action = Map.get(args, "action")

    argv =
      if is_binary(action) and action != "" and action != "list", do: argv ++ [action], else: argv

    run_mix_task("dala.emulators", argv)
  end

  defp cmd_screen(args) do
    action = Map.get(args, "action", "screenshot")
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--output", args["output"])
    argv = opt(argv, "--baseline", args["baseline"])
    argv = opt(argv, "--compare", args["compare"])
    argv = int_opt(argv, "--duration", args["duration"])

    argv =
      case action do
        "record" -> ["record" | argv]
        "baseline" -> argv
        "compare" -> argv
        _ -> argv
      end

    run_mix_task("dala.screen", argv)
  end

  defp cmd_logs(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--platform", args["platform"])
    argv = opt(argv, "--filter", args["filter"])
    argv = int_opt(argv, "--lines", args["lines"])
    argv = flag(argv, "--follow", truthy?(args["follow"]))
    run_mix_task("dala.logs", argv)
  end

  defp cmd_debug(args) do
    argv = []
    argv = opt(argv, "--node", args["node"])
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--action", args["action"])
    argv = opt(argv, "--expression", args["expression"])
    argv = opt(argv, "--module", args["module"])
    argv = opt(argv, "--function", args["function"])
    argv = int_opt(argv, "--timeout", args["timeout_ms"])
    run_mix_task("dala.debug", argv)
  end

  defp cmd_observer(args) do
    argv = []
    argv = opt(argv, "--node", args["node"])
    argv = opt(argv, "--action", args["action"])
    run_mix_task("dala.observer", argv)
  end

  defp cmd_trace(args) do
    argv = []
    argv = opt(argv, "--node", args["node"])
    argv = opt(argv, "--module", args["module"])
    argv = opt(argv, "--function", args["function"])
    argv = int_opt(argv, "--duration", args["duration"])
    argv = int_opt(argv, "--max-events", args["max_events"])
    run_mix_task("dala.trace", argv)
  end

  defp cmd_bench(args) do
    argv = []
    argv = opt(argv, "--node", args["node"])
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--profile", args["profile"])
    argv = int_opt(argv, "--duration", args["duration"])
    run_mix_task("dala.bench", argv)
  end

  defp cmd_shell(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--exec", args["exec"])
    argv = opt(argv, "--platform", args["platform"])
    run_mix_task("dala.shell", argv)
  end

  defp cmd_port(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = flag(argv, "--kill", truthy?(args["kill"]))
    run_mix_task("dala.port", argv)
  end

  defp cmd_reset(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--platform", args["platform"])
    argv = flag(argv, "--data", truthy?(args["data"]))
    run_mix_task("dala.reset", argv)
  end

  defp cmd_link(args) do
    url = Map.get(args, "url")

    if is_binary(url) and url != "" do
      argv = [url]
      argv = opt(argv, "--device", args["device"])
      argv = opt(argv, "--platform", args["platform"])
      run_mix_task("dala.link", argv)
    else
      {:error, DalaDev.MCP.Result.error("url is required", id: "mcp.input.invalid")}
    end
  end

  defp cmd_clipboard(args) do
    action = Map.get(args, "action", "get")

    argv =
      case action do
        "set" -> ["set", Map.get(args, "text", "")]
        _ -> ["get"]
      end

    argv = opt(argv, "--device", args["device"])
    run_mix_task("dala.clipboard", argv)
  end

  defp cmd_location(args) do
    action = Map.get(args, "action", "set")

    argv =
      case action do
        "clear" ->
          ["clear"]

        _ ->
          lat = args["lat"]
          lng = args["lng"]
          if is_number(lat) and is_number(lng), do: ["set", "#{lat},#{lng}"], else: ["set"]
      end

    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--platform", args["platform"])
    run_mix_task("dala.location", argv)
  end

  defp cmd_push_file(args) do
    local = Map.get(args, "local")

    if is_binary(local) do
      argv = [local]
      argv = if is_binary(args["remote"]), do: argv ++ [args["remote"]], else: argv
      argv = opt(argv, "--device", args["device"])
      argv = opt(argv, "--platform", args["platform"])
      argv = opt(argv, "--on_conflict", args["on_conflict"])
      run_mix_task("dala.push_file", argv)
    else
      {:error, DalaDev.MCP.Result.error("local is required", id: "mcp.input.invalid")}
    end
  end

  defp cmd_pull_file(args) do
    remote = Map.get(args, "remote")

    if is_binary(remote) do
      argv = [remote]
      argv = if is_binary(args["local"]), do: argv ++ [args["local"]], else: argv
      argv = opt(argv, "--device", args["device"])
      argv = opt(argv, "--platform", args["platform"])
      argv = opt(argv, "--on_conflict", args["on_conflict"])
      run_mix_task("dala.pull_file", argv)
    else
      {:error, DalaDev.MCP.Result.error("remote is required", id: "mcp.input.invalid")}
    end
  end

  defp cmd_sync(args) do
    local = Map.get(args, "local")
    remote = Map.get(args, "remote")

    if is_binary(local) and is_binary(remote) do
      argv = [local, remote]
      argv = opt(argv, "--device", args["device"])
      argv = opt(argv, "--platform", args["platform"])
      argv = opt(argv, "--direction", args["direction"])
      argv = flag(argv, "--delete", truthy?(args["delete"]))
      run_mix_task("dala.sync", argv)
    else
      {:error, DalaDev.MCP.Result.error("local and remote are required", id: "mcp.input.invalid")}
    end
  end

  defp cmd_file_ls(args) do
    argv = []
    argv = if is_binary(args["path"]), do: argv ++ [args["path"]], else: argv
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--platform", args["platform"])
    run_mix_task("dala.file_ls", argv)
  end

  defp cmd_install(_args), do: run_mix_task("dala.install", [])

  defp cmd_doctor(args) do
    argv = []
    argv = opt(argv, "--section", args["section"])
    run_mix_task("dala.doctor", argv)
  end

  defp cmd_provision(args) do
    argv = []
    argv = opt(argv, "--action", args["action"])
    argv = opt(argv, "--apple-id", args["apple_id"])
    argv = opt(argv, "--team-id", args["team_id"])
    run_mix_task("dala.provision", argv)
  end

  defp cmd_release(args) do
    argv = []
    argv = opt(argv, "--profile-uuid", args["profile_uuid"])
    argv = flag(argv, "--dry-run", truthy?(args["dry_run"]))
    run_mix_task("dala.release", argv)
  end

  defp cmd_release_android(args) do
    argv = []
    argv = flag(argv, "--dry-run", truthy?(args["dry_run"]))
    run_mix_task("dala.release.android", argv)
  end

  defp cmd_publish(args) do
    argv = []
    argv = opt(argv, "--ipa", args["ipa"])
    argv = opt(argv, "--api-key", args["api_key"])
    argv = opt(argv, "--api-issuer", args["api_issuer"])
    run_mix_task("dala.publish", argv)
  end

  defp cmd_publish_android(args) do
    argv = []
    argv = opt(argv, "--aab", args["aab"])
    argv = opt(argv, "--track", args["track"])
    run_mix_task("dala.publish.android", argv)
  end

  defp cmd_icon(args) do
    argv = []
    argv = opt(argv, "--source", args["source"])
    run_mix_task("dala.icon", argv)
  end

  defp cmd_cache(args) do
    action = Map.get(args, "action", "show")

    if action in ["clean", "clear"] and not truthy?(args["confirm"]) do
      {:error,
       DalaDev.MCP.Result.error("Destructive action requires explicit confirmation",
         id: "mcp.confirm.required",
         detail: "Set confirm=true to clear caches."
       )}
    else
      run_mix_task("dala.cache", if(action == "show", do: [], else: [action]))
    end
  end

  defp cmd_routes(args) do
    argv = []
    argv = flag(argv, "--strict", truthy?(args["strict"]))
    run_mix_task("dala.routes", argv)
  end

  defp cmd_gen_live_screen(args) do
    name = Map.get(args, "name")

    if is_binary(name) and name != "" do
      run_mix_task("dala.gen.live_screen", [name])
    else
      {:error, DalaDev.MCP.Result.error("name is required", id: "mcp.input.invalid")}
    end
  end

  defp cmd_server(args) do
    argv = []
    argv = int_opt(argv, "--port", args["port"])
    argv = flag(argv, "--open", truthy?(args["open"]))
    run_mix_task("dala.server", argv)
  end

  defp cmd_web(args) do
    argv = []
    argv = int_opt(argv, "--port", args["port"])
    argv = flag(argv, "--open", truthy?(args["open"]))
    run_mix_task("dala.web", argv)
  end

  defp cmd_enable(args) do
    argv = []
    argv = flag(argv, "--list", truthy?(args["list"]))

    argv =
      if is_binary(args["feature"]) and args["feature"] != "",
        do: argv ++ [args["feature"]],
        else: argv

    run_mix_task("dala.enable", argv)
  end

  defp cmd_otp(args) do
    action = Map.get(args, "action", "status")

    if action == "clear" and not truthy?(args["confirm"]) do
      {:error,
       DalaDev.MCP.Result.error("Destructive action requires explicit confirmation",
         id: "mcp.confirm.required",
         detail: "Set confirm=true to clear OTP packages."
       )}
    else
      argv = [action]
      argv = opt(argv, "--platform", args["platform"])
      run_mix_task("dala.otp", argv)
    end
  end

  defp cmd_mcp(_args) do
    {:ok,
     %{
       "message" =>
         "MCP stdio server is started via `mix dala.mcp`. Use this tool only as a command mapping; starting a nested stdio server from inside MCP is not supported.",
       "command" => "mix dala.mcp"
     }}
  end

  defp cmd_env(_args) do
    {:ok, DalaDev.MCP.Result.normalize(DalaDev.EnvSnapshot.collect())}
  rescue
    _e -> run_mix_task("dala.env", ["--json"])
  end

  defp cmd_battery_bench_android(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = int_opt(argv, "--duration", args["duration"])
    argv = flag(argv, "--no-build", truthy?(args["no_build"]))
    run_mix_task("dala.battery_bench_android", argv)
  end

  defp cmd_battery_bench_ios(args) do
    argv = []
    argv = opt(argv, "--device", args["device"])
    argv = opt(argv, "--wifi-ip", args["wifi_ip"])
    argv = int_opt(argv, "--duration", args["duration"])
    argv = flag(argv, "--no-build", truthy?(args["no_build"]))
    run_mix_task("dala.battery_bench_ios", argv)
  end

  # ---- helpers ----

  defp run_mix_task(task, argv) do
    Mix.Task.reenable(task)

    {output, result} =
      capture_io_with_result(fn ->
        try do
          Mix.Task.run(task, argv)
          :ok
        rescue
          e in Mix.Error -> {:error, Exception.message(e)}
          e -> {:error, Exception.message(e)}
        catch
          :exit, {:shutdown, 1} -> {:error, "Task exited with error"}
          :exit, reason -> {:error, inspect(reason)}
          kind, reason -> {:error, Exception.format(kind, reason, __STACKTRACE__)}
        end
      end)

    case result do
      :ok ->
        {:ok, %{"task" => task, "argv" => argv, "output" => output}}

      {:ok, value} ->
        {:ok,
         %{
           "task" => task,
           "argv" => argv,
           "output" => output,
           "result" => DalaDev.MCP.Result.normalize(value)
         }}

      {:error, msg} ->
        {:error,
         DalaDev.MCP.Result.error(msg,
           id: "mcp.task.failed",
           data: %{task: task, argv: argv, output: output}
         )}

      other ->
        {:ok,
         %{
           "task" => task,
           "argv" => argv,
           "output" => output,
           "result" => DalaDev.MCP.Result.normalize(other)
         }}
    end
  end

  defp capture_io_with_result(fun) do
    original_gl = Process.group_leader()
    {:ok, cap} = StringIO.open("")

    try do
      Process.group_leader(self(), cap)
      result = fun.()
      Process.group_leader(self(), original_gl)
      {out, _} = StringIO.contents(cap)
      {out, result}
    rescue
      e ->
        Process.group_leader(self(), original_gl)
        {out, _} = StringIO.contents(cap)
        {out, {:error, Exception.message(e)}}
    catch
      kind, reason ->
        Process.group_leader(self(), original_gl)
        {out, _} = StringIO.contents(cap)
        {out, {:error, Exception.format(kind, reason, __STACKTRACE__)}}
    after
      StringIO.close(cap)
    end
  end

  defp flag(argv, _flag, false), do: argv
  defp flag(argv, flag, true), do: argv ++ [flag]

  defp opt(argv, _flag, nil), do: argv
  defp opt(argv, _flag, ""), do: argv
  defp opt(argv, flag, value), do: argv ++ [flag, to_string(value)]

  defp int_opt(argv, _flag, nil), do: argv

  defp int_opt(argv, flag, value) when is_integer(value),
    do: argv ++ [flag, Integer.to_string(value)]

  defp int_opt(argv, flag, value), do: argv ++ [flag, to_string(value)]

  defp truthy?(true), do: true
  defp truthy?("true"), do: true
  defp truthy?(1), do: true
  defp truthy?(_), do: false

  defp safe_list(fun) do
    fun.()
  rescue
    _ -> []
  catch
    _, _ -> []
  end

  defp device_map(%_{} = device),
    do: device |> Map.from_struct() |> DalaDev.MCP.Result.normalize()

  defp device_map(device) when is_map(device), do: DalaDev.MCP.Result.normalize(device)
  defp device_map(device), do: %{"value" => inspect(device)}
end
