defmodule DalaDev.Doctor do
  @moduledoc """
  Environment, project, build, OTP cache, device, and runtime conflict checks.

  Checks are collected as structured `DalaDev.Diagnostic` values grouped into
  stable sections and can be rendered for humans (including `--quiet` and
  `--verbose`) or emitted as a single JSON document (`--json`). The same check
  collection is exposed through `preflight/2` for build/deploy/connect callers.
  """

  alias DalaDev.{CLI, Diagnostic, Diagnostics, Output, OtpDownloader}
  alias DalaDev.Doctor.Report

  @sections ["Tools", "Project", "Build", "OTP Cache", "Devices", "Environment"]

  @switches [
    json: :boolean,
    quiet: :boolean,
    verbose: :boolean,
    section: :keep
  ]

  @min_elixir "1.18.0"
  @min_otp 26
  @warn_otp 27
  @min_jdk 17

  @doc "Returns the canonical section names in display order."
  @spec section_names() :: [String.t()]
  def section_names, do: @sections

  @doc """
  CLI entrypoint. Parses doctor flags, runs the selected checks, renders human
  or JSON output, and raises `Mix.Error` when any error diagnostic is present.
  """
  @spec run([String.t()] | keyword()) :: :ok
  def run(args_or_opts \\ []) do
    {opts, error} =
      cond do
        cli_args?(args_or_opts) ->
          {parsed, positional, invalid} =
            CLI.parse(args_or_opts,
              strict: @switches,
              aliases: [q: :quiet, v: :verbose]
            )

          err = parse_error(parsed, positional, invalid)
          {parsed, err}

        Keyword.keyword?(args_or_opts) ->
          {args_or_opts, parse_error(args_or_opts, [], [])}

        true ->
          {[], "invalid arguments"}
      end

    CLI.configure_output(opts)

    case error do
      nil ->
        report = report(opts)
        emit(report, opts)
        fail_and_raise(report)

      message ->
        emit_usage_error(message, opts)
        Mix.raise(message)
    end
  end

  @doc """
  Collects checks without printing and returns a `DalaDev.Doctor.Report`.

  Options:
    * `:sections` — list of section names to execute (default: all)
    * `:cwd` — project directory (default: `File.cwd!()`)
    * `:platforms` — `:android` / `:ios` / `:ios_sim` / `:ios_device` filter
    * `:sys_cmd` / `:find_exe` — explicit seams (process dictionary seams remain supported)
    * `:load_config` — config loader seam
  """
  @spec report(keyword()) :: Report.t()
  def report(opts \\ []) do
    ctx = build_ctx(opts)
    selected = selected_sections(opts)

    sections =
      Enum.map(selected, fn title ->
        diagnostics =
          title
          |> section_diagnostics(ctx)
          |> filter_platforms(ctx.platforms)

        %{name: title, diagnostics: diagnostics}
      end)

    Report.new(sections)
  end

  @doc """
  Returns the relevant doctor diagnostics for preflight without printing.

  `selection` may be `:all`, `:doctor`, `:build`, `:deploy`, or `:connect`,
  a platform (`:android` / `:ios` / `:ios_sim` / `:ios_device`), a list of
  platforms, or a list of section names. Warnings are returned for callers to
  display; only `:error` diagnostics block operations.
  """
  @spec preflight(term(), keyword()) :: [Diagnostic.t()]
  def preflight(selection \\ :all, opts \\ []) do
    {sections, platforms} = resolve_preflight_selection(selection, opts)
    report_opts = opts |> Keyword.put(:sections, sections) |> Keyword.put(:platforms, platforms)
    report(report_opts).diagnostics
  end

  @doc "Convenience helper: true when `preflight/2` contains an error."
  @spec preflight_error?(term(), keyword()) :: boolean()
  def preflight_error?(selection \\ :all, opts \\ []) do
    selection |> preflight(opts) |> Diagnostics.any_error?()
  end

  # ── Rendering / exit ─────────────────────────────────────────────────────────

  defp emit(%Report{} = report, opts) do
    if Output.json?() do
      Output.json(Report.to_map(report))
    else
      Output.info("")
      Output.step("Dala Doctor")

      Enum.each(report.sections, fn %{name: title, diagnostics: diagnostics} ->
        Output.info("")
        Output.step(title)
        Diagnostics.render(diagnostics, verbose: Keyword.get(opts, :verbose, Output.verbose?()))
      end)

      Output.info("")
      summary = report |> Report.counts()

      cond do
        summary.error > 0 ->
          warn_str = if summary.warn > 0, do: ", #{summary.warn} warning(s)", else: ""

          Output.error(
            "#{summary.error} failure(s)#{warn_str}" <>
              " — fix the issues above and re-run mix dala.doctor."
          )

        summary.warn > 0 ->
          Output.warn(
            "#{summary.warn} warning(s) — optional items above may limit some features."
          )

        true ->
          Output.success("All checks passed.")
      end
    end

    :ok
  end

  defp fail_and_raise(%Report{} = report) do
    counts = Report.counts(report)

    if counts.error > 0 do
      message =
        "dala.doctor: #{counts.error} check(s) failed" <>
          if(counts.warn > 0, do: ", #{counts.warn} warning(s)", else: "")

      Mix.raise(message)
    else
      :ok
    end
  end

  defp emit_usage_error(message, opts) do
    if Output.json?() do
      Output.json(%{
        "ok" => false,
        "exit_code" => 1,
        "error" => message,
        "sections" => [],
        "diagnostics" => [
          Diagnostic.to_map(
            Diagnostic.error("doctor.cli.invalid_section", message,
              remediation: "Valid sections: #{Enum.join(@sections, ", ")}"
            )
          )
        ]
      })
    else
      Output.error(message)
      Output.hint("Valid sections: #{Enum.join(@sections, ", ")}")
    end

    _ = opts
    :ok
  end

  # ── Option parsing ───────────────────────────────────────────────────────────

  defp cli_args?(list) when is_list(list) do
    Enum.all?(list, &is_binary/1)
  end

  defp cli_args?(_), do: false

  defp parse_error(opts, positional, invalid) do
    cond do
      positional != [] ->
        "unexpected argument(s): #{Enum.join(positional, " ")}"

      invalid != [] ->
        "invalid option(s): #{Enum.map_join(invalid, ", ", fn {opt, _} -> opt end)}"

      true ->
        case validate_sections(Keyword.get_values(opts, :section) |> List.flatten()) do
          {:ok, _} -> nil
          {:error, message} -> message
        end
    end
  end

  defp validate_sections(requested) do
    requested
    |> Enum.flat_map(fn value -> String.split(value, ",") end)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn raw, {:ok, acc} ->
      case normalize_section(raw) do
        nil ->
          {:halt,
           {:error,
            "unknown doctor section #{inspect(raw)}. Valid sections: #{Enum.join(@sections, ", ")}"}}

        name ->
          {:cont, {:ok, acc ++ [name]}}
      end
    end)
  end

  defp normalize_section(raw) do
    normalized =
      raw
      |> to_string()
      |> String.trim()
      |> String.downcase()
      |> String.replace(Regex.compile!("[-_]+"), " ")

    Enum.find(@sections, fn name -> String.downcase(name) == normalized end)
  end

  defp selected_sections(opts) do
    requested =
      opts
      |> Keyword.get_values(:section)
      |> List.flatten()
      |> Enum.flat_map(fn value ->
        if is_binary(value), do: String.split(value, ","), else: [value]
      end)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case requested do
      [] ->
        opts[:sections] || @sections

      list ->
        case validate_sections(list) do
          {:ok, names} -> if opts[:sections], do: names -- (names -- opts[:sections]), else: names
          {:error, _} -> opts[:sections] || @sections
        end
    end
  end

  defp resolve_preflight_selection(selection, opts) do
    requested_sections = opts[:sections]
    requested_platforms = normalize_platforms(opts[:platforms])

    {sections, platforms} =
      case selection do
        :all ->
          {@sections, requested_platforms}

        :doctor ->
          {@sections, requested_platforms}

        :build ->
          {["Tools", "Project", "Build", "OTP Cache"], requested_platforms}

        :native_build ->
          {["Tools", "Project", "Build", "OTP Cache"], requested_platforms}

        :deploy ->
          {["Tools", "Project", "Devices"], requested_platforms}

        :deploy_native ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], requested_platforms}

        :native_deploy ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], requested_platforms}

        :connect ->
          {["Tools", "Project", "Devices"], requested_platforms}

        :android ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], [:android]}

        :ios ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], [:ios]}

        :ios_sim ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], [:ios_sim]}

        :ios_device ->
          {["Tools", "Project", "Build", "OTP Cache", "Devices"], [:ios_device]}

        list when is_list(list) and list != [] ->
          cond do
            Enum.all?(list, &is_binary/1) ->
              {list, requested_platforms}

            Enum.all?(list, &(&1 in [:android, :ios, :ios_sim, :ios_device])) ->
              {["Tools", "Project", "Build", "OTP Cache", "Devices"], list}

            true ->
              {@sections, requested_platforms}
          end

        _ ->
          {@sections, requested_platforms}
      end

    sections = requested_sections || sections
    platforms = if requested_platforms == nil, do: platforms, else: requested_platforms
    {sections, platforms}
  end

  defp normalize_platforms(nil), do: nil
  defp normalize_platforms(p) when is_atom(p), do: [p]
  defp normalize_platforms(list) when is_list(list), do: list
  defp normalize_platforms(_), do: nil

  # ── Context / seams ──────────────────────────────────────────────────────────

  defp build_ctx(opts) do
    %{
      cwd: opts[:cwd] || File.cwd!(),
      opts: opts,
      platforms: normalize_platforms(opts[:platforms]),
      sys_cmd: opts[:sys_cmd] || Process.get(:dala_doctor_sys_cmd),
      find_exe: opts[:find_exe] || Process.get(:dala_doctor_find_exe)
    }
  end

  defp path(ctx, rel), do: Path.join(ctx.cwd, rel)

  defp sys_cmd(ctx, cmd, args, opts \\ [stderr_to_stdout: true]) do
    runner = ctx.sys_cmd || (&System.cmd/3)

    try do
      runner.(cmd, args, opts)
    rescue
      e in ErlangError ->
        case e.original do
          :enoent -> {"executable not found: #{cmd}", 127}
          _ -> {"command failed: #{Exception.message(e)}", 1}
        end

      e ->
        {"command failed: #{Exception.message(e)}", 1}
    catch
      kind, value ->
        {"command failed: #{inspect({kind, value})}", 1}
    end
  end

  defp find_exe(ctx, name) do
    finder = ctx.find_exe || (&System.find_executable/1)

    try do
      finder.(name)
    rescue
      _ -> nil
    end
  end

  defp cmd_data(command, args, result) do
    {out, rc} =
      case result do
        {out, rc} -> {to_string(out || ""), rc}
        _ -> {"", 1}
      end

    text = out |> to_string() |> String.trim() |> excerpt()

    %{
      command: Enum.join([command | Enum.map(args, &to_string/1)], " "),
      exit_code: rc,
      output: text
    }
  end

  defp cmd_detail(prefix, result) do
    {out, rc} =
      case result do
        {out, rc} -> {to_string(out || ""), rc}
        _ -> {"", 1}
      end

    trimmed = String.trim(out)

    cond do
      trimmed == "" -> "#{prefix} (exit #{rc})"
      true -> "#{prefix} (exit #{rc})\n#{excerpt(trimmed)}"
    end
  end

  defp excerpt(text, max_bytes \\ 4_000)
  defp excerpt(text, _max) when not is_binary(text), do: ""
  defp excerpt(text, max) when byte_size(text) <= max, do: text

  defp excerpt(text, max) do
    lines = String.split(text, "\n")
    keep = min(length(lines), 40)
    tail = lines |> Enum.take(-keep) |> Enum.join("\n")

    if byte_size(tail) <= max do
      tail
    else
      binary_part(tail, byte_size(tail) - max, max)
    end
  end

  # ── Section collection ───────────────────────────────────────────────────────

  defp section_diagnostics("Tools", ctx), do: check_tools(ctx)
  defp section_diagnostics("Project", ctx), do: check_project(ctx)
  defp section_diagnostics("Build", ctx), do: check_build(ctx)
  defp section_diagnostics("OTP Cache", ctx), do: check_otp_cache(ctx)
  defp section_diagnostics("Devices", ctx), do: check_devices(ctx)
  defp section_diagnostics("Environment", ctx), do: check_environment(ctx)
  defp section_diagnostics(_, _ctx), do: []

  defp filter_platforms(diagnostics, nil), do: diagnostics

  defp filter_platforms(diagnostics, platforms) do
    normalized = normalize_platform_list(platforms)

    Enum.filter(diagnostics, fn %Diagnostic{data: data} ->
      platform = platform_of(data)

      is_nil(platform) or platform_match?(platform, normalized)
    end)
  end

  defp normalize_platform_list(list) do
    Enum.flat_map(list, fn
      :ios -> [:ios, :ios_sim, :ios_device]
      other -> [other]
    end)
  end

  defp platform_of(data) when is_map(data) do
    data[:platform] || data["platform"]
  end

  defp platform_match?(:android, platforms), do: :android in platforms

  defp platform_match?(:ios, platforms),
    do: :ios in platforms or :ios_sim in platforms or :ios_device in platforms

  defp platform_match?(:ios_sim, platforms), do: :ios_sim in platforms or :ios in platforms
  defp platform_match?(:ios_device, platforms), do: :ios_device in platforms or :ios in platforms
  defp platform_match?(other, platforms), do: other in platforms

  # ── Tool checks ──────────────────────────────────────────────────────────────

  defp check_tools(ctx) do
    has_android? = File.dir?(path(ctx, "android"))
    has_ios? = File.exists?(path(ctx, "ios/build.sh"))

    base =
      [
        check_version_manager(ctx),
        check_elixir(),
        check_otp(),
        check_hex(),
        check_epmd(ctx),
        check_adb(ctx),
        check_adb_health(ctx),
        check_xcrun(ctx)
      ]

    xcode_check =
      if macos?() and find_exe(ctx, "xcrun") do
        [check_xcodebuild(ctx)]
      else
        []
      end

    android_checks =
      if has_android? do
        [check_java(ctx), check_android_sdk(ctx), check_android_gradlew(ctx)]
      else
        []
      end

    ios_checks =
      if has_ios? and macos?() do
        [
          check_required(ctx, "python3", "doctor.tools.ios_python3"),
          check_required(ctx, "rsync", "doctor.tools.ios_rsync")
        ]
      else
        []
      end

    optional_checks = [
      check_optional(
        ctx,
        "ideviceinfo",
        "optional — needed for iOS physical device battery benchmarks",
        "brew install libimobiledevice"
      )
    ]

    (base ++ xcode_check ++ android_checks ++ ios_checks ++ optional_checks)
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
  end

  defp check_version_manager(ctx) do
    cond do
      found = find_exe(ctx, "mise") ->
        Diagnostic.ok("doctor.tools.version_manager", "version manager — mise (#{found})")

      found = find_exe(ctx, "asdf") ->
        Diagnostic.ok("doctor.tools.version_manager", "version manager — asdf (#{found})")

      true ->
        Diagnostic.warn(
          "doctor.tools.version_manager",
          "version manager — neither mise nor asdf detected",
          remediation: [
            "Dala requires specific Elixir and OTP versions that must match the device runtime. A version manager installs the exact toolchain from your project's .tool-versions file.",
            "brew install mise            https://mise.jdx.dev",
            "brew install asdf            https://asdf-vm.com",
            "After installing, run:  mise install  or  asdf install"
          ],
          data: %{method: "path_lookup"}
        )
    end
  end

  defp check_elixir do
    vsn = System.version()

    if Version.compare(vsn, @min_elixir) == :lt do
      Diagnostic.error(
        "doctor.tools.elixir",
        "Elixir #{vsn} — dala requires Elixir #{@min_elixir} or later",
        remediation: [elixir_upgrade_hint()],
        data: %{active: vsn, required: @min_elixir}
      )
    else
      Diagnostic.ok("doctor.tools.elixir", "Elixir #{vsn}", data: %{active: vsn})
    end
  end

  defp check_otp do
    otp = :erlang.system_info(:otp_release) |> to_string()
    n = String.to_integer(otp)

    cond do
      n < @min_otp ->
        Diagnostic.error(
          "doctor.tools.otp",
          "OTP #{otp} — OTP #{@min_otp} or later required",
          remediation: [elixir_upgrade_hint()],
          data: %{active: otp, required: @min_otp}
        )

      n < @warn_otp ->
        Diagnostic.warn(
          "doctor.tools.otp",
          "OTP #{otp} — OTP #{@warn_otp}+ recommended (device runtime is OTP 28)",
          remediation: [elixir_upgrade_hint()],
          data: %{active: otp, recommended: @warn_otp}
        )

      true ->
        erts = :erlang.system_info(:version) |> to_string()

        Diagnostic.ok("doctor.tools.otp", "OTP #{otp} (ERTS #{erts})",
          data: %{active: otp, erts: erts}
        )
    end
  end

  defp check_hex do
    vsn =
      case Application.load(:hex) do
        :ok -> Application.spec(:hex, :vsn) |> to_string()
        {:error, {:already_loaded, _}} -> Application.spec(:hex, :vsn) |> to_string()
        {:error, _} -> nil
      end

    cond do
      is_nil(vsn) ->
        Diagnostic.error(
          "doctor.tools.hex",
          "Hex — not installed (required to fetch and manage dependencies)",
          remediation: ["mix local.hex"]
        )

      Version.compare(vsn, "2.0.0") == :lt ->
        Diagnostic.warn(
          "doctor.tools.hex",
          "Hex #{vsn} — version 2.0 or later recommended",
          remediation: ["mix local.hex --force"],
          data: %{active: vsn}
        )

      true ->
        Diagnostic.ok("doctor.tools.hex", "Hex #{vsn}", data: %{active: vsn})
    end
  end

  defp elixir_upgrade_hint do
    """
    Upgrade Elixir to #{@min_elixir} or later. Common methods:
          mix local.elixir --force      # patch updates within the same minor version
          mise install elixir@latest    # mise
          asdf install elixir latest    # asdf
          brew upgrade elixir           # Homebrew
          https://elixir-lang.org/install.html
    """
    |> String.trim()
  end

  defp check_epmd(ctx) do
    case find_exe(ctx, "epmd") do
      nil ->
        Diagnostic.error(
          "doctor.tools.epmd",
          "epmd — not found in PATH (required for Erlang distribution / mix dala.connect)",
          remediation: [
            "Ensure OTP's bin directory is in PATH. On Nix: add epmd to your shell environment."
          ],
          data: %{tool: "epmd"}
        )

      found ->
        result = sys_cmd(ctx, "epmd", ["-names"])

        case result do
          {_, 0} ->
            Diagnostic.ok("doctor.tools.epmd", "epmd — #{found}",
              data: cmd_data("epmd -names", [], result)
            )

          {_out, _rc} ->
            Diagnostic.warn(
              "doctor.tools.epmd",
              "#{found} found but not running — mix dala.connect will attempt to start it",
              detail: cmd_detail("epmd -names failed", result),
              remediation: ["Run `epmd -daemon` if dala.connect fails to start distribution"],
              data: Map.put(cmd_data("epmd -names", [], result), :path, found)
            )
        end
    end
  end

  defp check_adb(ctx) do
    case find_exe(ctx, "adb") do
      nil ->
        install =
          if macos?(),
            do: "brew install --cask android-platform-tools",
            else: "sudo apt install adb"

        Diagnostic.error(
          "doctor.tools.adb",
          "adb — required to deploy to Android devices and emulators",
          remediation: [
            "Install Android SDK Platform Tools: https://developer.android.com/tools/releases/platform-tools",
            "or: #{install}"
          ],
          data: %{tool: "adb"}
        )

      found ->
        Diagnostic.ok("doctor.tools.adb", "adb — #{found}",
          data: %{tool: "adb", path: found, platform: :android}
        )
    end
  end

  defp check_adb_health(ctx) do
    case find_exe(ctx, "adb") do
      nil ->
        nil

      found ->
        result = sys_cmd(ctx, "adb", ["version"])
        {out, rc} = normalize_result(result)

        cond do
          rc == 0 ->
            version_line =
              out |> String.split("\n") |> List.first() |> to_string() |> String.trim()

            summary = if version_line == "", do: "adb responsive (#{found})", else: version_line

            Diagnostic.ok("doctor.tools.adb_health", summary,
              data: Map.put(cmd_data("adb version", [], result), :platform, :android)
            )

          String.trim(out) == "" ->
            # Some command seams only mock specific subcommands; an empty failed
            # response cannot prove the binary is unhealthy.
            Diagnostic.ok(
              "doctor.tools.adb_health",
              "adb responsive (version unavailable) — #{found}",
              data: Map.put(cmd_data("adb version", [], result), :platform, :android)
            )

          true ->
            Diagnostic.warn(
              "doctor.tools.adb_health",
              "adb health check failed (exit #{rc})",
              detail: cmd_detail("adb version failed", result),
              remediation: [
                "Reinstall Android platform-tools and make sure adb is on PATH.",
                "Verify with: adb version"
              ],
              data:
                Map.merge(cmd_data("adb version", [], result), %{tool: "adb", platform: :android})
            )
        end
    end
  end

  defp check_xcrun(ctx) do
    if macos?() do
      case find_exe(ctx, "xcrun") do
        nil ->
          Diagnostic.error(
            "doctor.tools.xcrun",
            "xcrun — required to build and run iOS simulator apps",
            remediation: ["Install Xcode command-line tools: xcode-select --install"],
            data: %{tool: "xcrun", platform: :ios}
          )

        found ->
          Diagnostic.ok("doctor.tools.xcrun", "xcrun — #{found}",
            data: %{tool: "xcrun", path: found, platform: :ios}
          )
      end
    else
      Diagnostic.ok("doctor.tools.xcrun", "xcrun — skipped (not macOS)", data: %{platform: :ios})
    end
  end

  defp check_xcodebuild(ctx) do
    if macos?() do
      cond do
        is_nil(find_exe(ctx, "xcodebuild")) ->
          Diagnostic.error(
            "doctor.tools.xcodebuild",
            "xcodebuild — not found (required for iOS builds)",
            remediation: ["Install Xcode from the App Store, then run: xcode-select --install"],
            data: %{tool: "xcodebuild", platform: :ios}
          )

        true ->
          result = sys_cmd(ctx, "xcodebuild", ["-version"])

          case result do
            {out, 0} ->
              version_line =
                out |> String.split("\n") |> List.first() |> to_string() |> String.trim()

              major =
                case Regex.run(Regex.compile!("Xcode (\\d+)"), version_line) do
                  [_, v] -> String.to_integer(v)
                  nil -> 99
                end

              if major >= 15 do
                Diagnostic.ok("doctor.tools.xcodebuild", version_line,
                  data: Map.put(cmd_data("xcodebuild -version", [], result), :platform, :ios)
                )
              else
                Diagnostic.error(
                  "doctor.tools.xcodebuild",
                  "Xcode #{major} found — Xcode 15 or later required",
                  detail: cmd_detail("xcodebuild -version", result),
                  remediation: ["Update Xcode from the App Store or developer.apple.com"],
                  data: Map.put(cmd_data("xcodebuild -version", [], result), :platform, :ios)
                )
              end

            other ->
              Diagnostic.warn(
                "doctor.tools.xcodebuild",
                "xcodebuild found but xcodebuild -version failed",
                detail: cmd_detail("xcodebuild -version failed", other),
                remediation: [
                  "Open Xcode once to finish installation, then run: xcodebuild -version",
                  "Or run: xcode-select --install"
                ],
                data: Map.put(cmd_data("xcodebuild -version", [], other), :platform, :ios)
              )
          end
      end
    else
      Diagnostic.ok("doctor.tools.xcodebuild", "xcodebuild — skipped (not macOS)",
        data: %{platform: :ios}
      )
    end
  end

  defp check_java(ctx) do
    case find_exe(ctx, "java") do
      nil ->
        Diagnostic.error(
          "doctor.tools.android_java",
          "java — required by Gradle to build the Android APK",
          remediation: [
            "Install a JDK: #{String.replace(java_install_hint(), "\n", " ")}"
          ],
          data: %{tool: "java", platform: :android}
        )

      found ->
        result = sys_cmd(ctx, found, ["-version"])
        {out, rc} = normalize_result(result)
        version_line = out |> String.split("\n") |> List.first() |> to_string() |> String.trim()

        major =
          case Regex.run(Regex.compile!("version \"(\\d+)"), version_line,
                 capture: :all_but_first
               ) do
            [v] -> String.to_integer(v)
            _ -> 0
          end

        data = Map.put(cmd_data("#{found} -version", [], result), :platform, :android)

        cond do
          major == 0 and rc != 0 ->
            Diagnostic.error(
              "doctor.tools.android_java",
              "java -version failed (exit #{rc})",
              detail: cmd_detail("java -version failed", result),
              remediation: [
                "Install a supported JDK: #{String.replace(java_install_hint(), "\n", " ")}"
              ],
              data: data
            )

          major > 0 and major < @min_jdk ->
            Diagnostic.error(
              "doctor.tools.android_java",
              "JDK #{major} found — JDK #{@min_jdk}+ required by Android Gradle Plugin 8.x",
              detail: version_line,
              remediation: [
                "Install a supported JDK: #{String.replace(java_install_hint(), "\n", " ")}"
              ],
              data: Map.put(data, :jdk_major, major)
            )

          major > 21 ->
            Diagnostic.warn(
              "doctor.tools.android_java",
              "#{version_line} — JDK #{major} detected",
              detail: version_line,
              remediation: [
                "AGP 8.2.0 is tested through JDK 21. JDK #{major} may cause Kotlin compilation errors. Switch to JDK 17 or 21.\n" <>
                  "macOS: brew install --cask temurin@21 && export JAVA_HOME=$(/usr/libexec/java_home -v 21)\n" <>
                  "Ubuntu/Debian: sudo apt install openjdk-21-jdk && sudo update-alternatives --config java\n" <>
                  "Arch: sudo pacman -S jdk21-openjdk && sudo archlinux-java set java-21-openjdk\n" <>
                  "Fedora: sudo dnf install java-21-openjdk && sudo alternatives --config java"
              ],
              data: Map.put(data, :jdk_major, major)
            )

          major == 0 ->
            Diagnostic.warn(
              "doctor.tools.android_java",
              "java found but version could not be determined",
              detail: cmd_detail("java -version", result),
              remediation: ["Verify with: java -version; install JDK 17 or 21 if needed."],
              data: data
            )

          true ->
            Diagnostic.ok(
              "doctor.tools.android_java",
              version_line,
              data: Map.merge(data, %{jdk_major: major})
            )
        end
    end
  end

  defp java_install_hint do
    if macos?() do
      "brew install --cask temurin or install Android Studio which bundles a JDK"
    else
      "sudo apt install openjdk-21-jdk then export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64 or install Android Studio"
    end
  end

  defp check_android_sdk(ctx) do
    env_sdk = System.get_env("ANDROID_HOME") || System.get_env("ANDROID_SDK_ROOT")

    cond do
      is_binary(env_sdk) and File.dir?(env_sdk) ->
        Diagnostic.ok("doctor.tools.android_sdk", "Android SDK — #{env_sdk}",
          data: %{tool: "android_sdk", path: env_sdk, platform: :android}
        )

      is_binary(env_sdk) ->
        Diagnostic.error(
          "doctor.tools.android_sdk",
          "Android SDK — ANDROID_HOME/ANDROID_SDK_ROOT points to missing path: #{env_sdk}",
          remediation: ["Install Android Studio or set ANDROID_HOME to a valid SDK path"],
          data: %{tool: "android_sdk", path: env_sdk, platform: :android}
        )

      true ->
        case read_local_properties_sdk(ctx) do
          {:ok, sdk_dir} ->
            if File.dir?(sdk_dir) do
              Diagnostic.ok("doctor.tools.android_sdk", "Android SDK — #{sdk_dir}",
                data: %{tool: "android_sdk", path: sdk_dir, platform: :android}
              )
            else
              Diagnostic.error(
                "doctor.tools.android_sdk",
                "Android SDK — local.properties sdk.dir points to missing path: #{sdk_dir}",
                detail: path(ctx, "android/local.properties"),
                remediation: [
                  "Set ANDROID_HOME to a valid SDK path or fix sdk.dir in android/local.properties"
                ],
                data: %{tool: "android_sdk", path: sdk_dir, platform: :android}
              )
            end

          {:error, reason} ->
            Diagnostic.error(
              "doctor.tools.android_sdk",
              "android/local.properties could not be read: #{format_fs_reason(reason)}",
              detail: path(ctx, "android/local.properties"),
              remediation: [
                "Make the file readable (chmod 644 android/local.properties) or regenerate it with mix dala.install"
              ],
              data: %{tool: "android_sdk", file: "android/local.properties", platform: :android}
            )

          :missing ->
            default_path =
              if macos?(), do: "$HOME/Library/Android/sdk", else: "$HOME/Android/Sdk"

            Diagnostic.warn(
              "doctor.tools.android_sdk",
              "Android SDK — ANDROID_HOME not set and sdk.dir not found in android/local.properties",
              remediation: [
                "Set ANDROID_HOME in your shell profile:\n      export ANDROID_HOME=#{default_path}",
                "or open the android/ folder in Android Studio (it writes local.properties)"
              ],
              data: %{tool: "android_sdk", platform: :android}
            )
        end
    end
  end

  defp read_local_properties_sdk(ctx) do
    file = path(ctx, "android/local.properties")

    case File.read(file) do
      {:ok, content} ->
        case Regex.run(Regex.compile!("^\\s*sdk\\.dir\\s*=\\s*(.+?)\\s*$", "m"), content) do
          [_, sdk] -> {:ok, String.trim(sdk) |> Path.expand()}
          _ -> :missing
        end

      {:error, :enoent} ->
        :missing

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp check_android_gradlew(ctx) do
    gradlew = path(ctx, "android/gradlew")

    cond do
      not File.exists?(gradlew) ->
        Diagnostic.error(
          "doctor.tools.android_gradle",
          "android/gradlew not found — Android wrapper is required for native builds",
          remediation: [
            "Regenerate the Android scaffold with mix dala.install, or run `gradle wrapper` in android/."
          ],
          data: %{tool: "gradlew", platform: :android}
        )

      not executable_file?(gradlew) ->
        Diagnostic.error(
          "doctor.tools.android_gradle",
          "android/gradlew is not executable",
          remediation: ["Run: chmod +x android/gradlew"],
          data: %{tool: "gradlew", path: gradlew, platform: :android}
        )

      true ->
        Diagnostic.ok("doctor.tools.android_gradle", "android/gradlew — executable",
          data: %{tool: "gradlew", path: gradlew, platform: :android}
        )
    end
  end

  defp executable_file?(path) do
    case File.stat(path) do
      {:ok, %File.Stat{mode: mode}} -> Bitwise.band(mode, 0o111) != 0
      _ -> false
    end
  end

  defp check_required(ctx, cmd, id) do
    case find_exe(ctx, cmd) do
      nil ->
        {detail, fix} =
          case cmd do
            "python3" ->
              {"required by ios/build.sh to detect the booted simulator",
               "python3 is included with macOS Xcode command-line tools: xcode-select --install"}

            "rsync" ->
              {"required by ios/build.sh to sync the OTP runtime to ~/.dala/runtime/ios-sim",
               "rsync is included with macOS — if missing: brew install rsync"}

            _ ->
              {"required by the iOS build toolchain",
               "Install Xcode command-line tools: xcode-select --install"}
          end

        Diagnostic.error(id, "#{cmd} — #{detail}",
          remediation: [fix],
          data: %{tool: cmd, platform: :ios}
        )

      found ->
        Diagnostic.ok(id, "#{cmd} — #{found}", data: %{tool: cmd, path: found, platform: :ios})
    end
  end

  defp check_optional(ctx, cmd, detail, fix) do
    case find_exe(ctx, cmd) do
      nil ->
        Diagnostic.warn(
          "doctor.tools.#{cmd}",
          "#{cmd} — #{detail}",
          remediation: [fix],
          data: %{tool: cmd}
        )

      found ->
        Diagnostic.ok("doctor.tools.#{cmd}", "#{cmd} — #{found}", data: %{tool: cmd, path: found})
    end
  end

  # ── Project checks ───────────────────────────────────────────────────────────

  defp check_project(ctx) do
    if File.exists?(path(ctx, "mix.exs")) do
      do_check_project(ctx)
    else
      [
        Diagnostic.warn(
          "doctor.project.mix_exs",
          "not in a Mix project directory — skipping project checks",
          remediation: ["Run dala.doctor from your Mix project root."]
        )
      ]
    end
  end

  defp do_check_project(ctx) do
    config_diagnostics = project_config_diagnostics(ctx)
    config_diagnostics ++ List.wrap(check_launcher_icons(ctx))
  end

  defp project_config_diagnostics(ctx) do
    dala_exs_path = path(ctx, "dala.exs")

    if not File.exists?(dala_exs_path) do
      [
        Diagnostic.error(
          "doctor.project.dala_exs",
          "dala.exs — not found in #{ctx.cwd}",
          remediation: ["Run:  mix dala.install"],
          data: %{file: dala_exs_path}
        )
      ]
    else
      case load_dala_config(ctx, dala_exs_path) do
        {:error, reason} ->
          [
            Diagnostic.error(
              "doctor.project.dala_exs",
              "dala.exs — could not be parsed",
              detail: "#{dala_exs_path}\n#{reason}",
              remediation: [
                "Fix the syntax or configuration error in dala.exs.",
                "Or regenerate it with: mix dala.install"
              ],
              data: %{file: dala_exs_path, error: reason}
            )
          ]

        {:ok, cfg} ->
          [
            Diagnostic.ok("doctor.project.dala_exs", "dala.exs — found",
              data: %{file: dala_exs_path}
            ),
            check_cfg_path(ctx, cfg, :dala_dir, "path to the dala library repo", [
              "Run:  mix dala.install",
              "or add to dala.exs: config :dala_dev, dala_dir: \"/path/to/dala\""
            ]),
            check_cfg_path(ctx, cfg, :elixir_lib, "path to the Elixir stdlib lib directory", [
              "Run:  mix dala.install",
              "or add to dala.exs: config :dala_dev, elixir_lib: \"/path/to/elixir/lib\""
            ]),
            check_bundle_id(cfg),
            check_tool_versions(ctx)
          ]
      end
    end
  end

  defp load_dala_config(ctx, file) do
    case ctx.opts[:load_config] do
      fun when is_function(fun, 1) -> normalize_loaded_config(safe_call(fn -> fun.(file) end))
      fun when is_function(fun, 0) -> normalize_loaded_config(safe_call(fun))
      _ -> read_config_file(file)
    end
  end

  defp safe_call(fun) do
    try do
      {:ok, fun.()}
    rescue
      e -> {:error, {e.__struct__, Exception.message(e)}}
    catch
      kind, value -> {:error, {kind, value}}
    end
  end

  defp normalize_loaded_config({:ok, {:error, reason}}), do: {:error, format_config_error(reason)}
  defp normalize_loaded_config({:error, reason}), do: {:error, format_config_error(reason)}

  defp normalize_loaded_config({:ok, config}) when is_list(config) do
    cfg = Keyword.get(config, :dala_dev, [])

    if Keyword.keyword?(cfg),
      do: {:ok, cfg},
      else: {:error, "config :dala_dev must be a keyword list"}
  end

  defp normalize_loaded_config({:ok, other}),
    do: {:error, "configuration did not evaluate to a keyword list (#{inspect(other)})"}

  defp read_config_file(file) do
    case File.read(file) do
      {:ok, _content} ->
        try do
          config = Config.Reader.read!(file)
          normalize_loaded_config({:ok, config})
        rescue
          e -> {:error, "#{Exception.message(e)}"}
        catch
          kind, value -> {:error, "#{kind}: #{inspect(value)}"}
        end

      {:error, reason} ->
        {:error, "could not read file: #{format_fs_reason(reason)}"}
    end
  end

  defp format_config_error({%_{} = e, message}), do: "#{inspect(e.__struct__)}: #{message}"
  defp format_config_error({kind, value}), do: "#{kind}: #{inspect(value)}"
  defp format_config_error(reason) when is_binary(reason), do: reason
  defp format_config_error(reason), do: inspect(reason)

  defp check_cfg_path(_ctx, cfg, key, description, remediation) do
    id = "doctor.project.#{key}"
    val = cfg[key]

    cond do
      is_nil(val) ->
        Diagnostic.error(id, "#{key} — not set in dala.exs (#{description})",
          remediation: remediation,
          data: %{key: key}
        )

      is_binary(val) and String.contains?(val, "/path/to/") ->
        Diagnostic.error(id, "#{key} — still has placeholder value: #{val}",
          remediation: remediation,
          data: %{key: key, value: val}
        )

      not is_binary(val) ->
        Diagnostic.error(id, "#{key} — invalid value: #{inspect(val)}",
          remediation: remediation,
          data: %{key: key, value: val}
        )

      not File.exists?(Path.expand(val)) ->
        Diagnostic.error(id, "#{key} — path not found: #{val}",
          remediation: ["Update dala.exs — the path must exist on this machine"],
          data: %{key: key, value: val}
        )

      true ->
        Diagnostic.ok(id, "#{key} — #{Path.expand(val)}",
          data: %{key: key, value: val, path: Path.expand(val)}
        )
    end
  end

  defp check_bundle_id(cfg) do
    case cfg[:bundle_id] do
      nil ->
        Diagnostic.warn(
          "doctor.project.bundle_id",
          "bundle_id — not set in dala.exs (only needed for dala.battery_bench)",
          remediation: ["Add to dala.exs: config :dala_dev, bundle_id: \"com.example.myapp\""]
        )

      id when is_binary(id) and id != "" ->
        Diagnostic.ok("doctor.project.bundle_id", id, data: %{bundle_id: id})

      other ->
        Diagnostic.warn(
          "doctor.project.bundle_id",
          "bundle_id — invalid value: #{inspect(other)}",
          remediation: ["Add to dala.exs: config :dala_dev, bundle_id: \"com.example.myapp\""]
        )
    end
  end

  defp check_tool_versions(ctx) do
    file = path(ctx, ".tool-versions")

    case File.read(file) do
      {:error, :enoent} ->
        Diagnostic.ok(
          "doctor.project.tool_versions",
          ".tool-versions — not declared (using active toolchain)"
        )

      {:error, reason} ->
        Diagnostic.error(
          "doctor.project.tool_versions",
          ".tool-versions could not be read: #{format_fs_reason(reason)}",
          detail: file,
          remediation: [
            "Make .tool-versions readable (chmod 644 .tool-versions) or remove it to use the active toolchain."
          ],
          data: %{file: file}
        )

      {:ok, content} ->
        expectations = parse_tool_versions(content)
        mismatches = tool_version_mismatches(expectations)

        active = %{
          elixir: System.version(),
          otp: :erlang.system_info(:otp_release) |> to_string()
        }

        if mismatches == [] do
          summary =
            if expectations == %{} do
              ".tool-versions — no Elixir/OTP expectations"
            else
              ".tool-versions — active Elixir #{active.elixir} / OTP #{active.otp} satisfies expectations"
            end

          Diagnostic.ok("doctor.project.tool_versions", summary,
            data: %{expectations: expectations, active: active}
          )
        else
          detail =
            mismatches
            |> Enum.map(fn {tool, expected, actual} ->
              "#{tool}: expected #{expected}, active #{actual}"
            end)
            |> Enum.join("\n")

          Diagnostic.warn(
            "doctor.project.tool_versions",
            ".tool-versions toolchain mismatch",
            detail: detail,
            remediation: [
              "Install or select the declared toolchain: mise install (or asdf install)",
              "Or update .tool-versions to match the active Elixir/OTP versions."
            ],
            data: %{
              expectations: expectations,
              active: active,
              mismatches: Enum.map(mismatches, &elem(&1, 0))
            }
          )
        end
    end
  end

  defp check_launcher_icons(ctx) do
    case DalaDev.IconGenerator.missing_launcher_icons(ctx.cwd) do
      [] ->
        nil

      missing ->
        references = Enum.join(missing, ", ")

        Diagnostic.warn(
          "doctor.project.launcher_icon",
          "launcher icon — #{references} referenced in manifest but missing (run mix dala.icon)",
          detail:
            "AndroidManifest.xml references #{references}, but no matching file exists under android/app/src/main/res/.",
          remediation: [
            "Run `mix dala.icon` to generate launcher icons (custom icon).",
            "Or run `mix dala.install` to regenerate placeholder icons."
          ],
          data: %{missing: missing}
        )
    end
  end

  defp parse_tool_versions(content) do
    content
    |> String.split("\n")
    |> Enum.reduce(%{}, fn line, acc ->
      trimmed = line |> String.split("#", parts: 2) |> hd() |> String.trim()

      case String.split(trimmed, Regex.compile!("\\s+"), trim: true) do
        [tool, version | _] when tool in ["elixir", "erlang", "otp"] ->
          key = if tool == "otp", do: "erlang", else: tool
          Map.put_new(acc, key, version)

        _ ->
          acc
      end
    end)
  end

  defp tool_version_mismatches(expectations) do
    elixir_mismatches =
      case expectations["elixir"] do
        nil -> []
        raw -> compare_expectation("elixir", raw, System.version())
      end

    otp_mismatches =
      case expectations["erlang"] do
        nil ->
          []

        raw ->
          compare_expectation("erlang", raw, :erlang.system_info(:otp_release) |> to_string())
      end

    elixir_mismatches ++ otp_mismatches
  end

  defp compare_expectation(tool, raw, active) do
    expected = parse_version_prefix(raw)

    cond do
      expected == nil ->
        [{tool, raw, active}]

      tool == "erlang" ->
        active_normalized = normalize_version(active)
        expected_normalized = normalize_version(expected)

        if major_version(active_normalized) == major_version(expected_normalized) do
          []
        else
          [{tool, raw, active}]
        end

      true ->
        if normalize_version(active) == normalize_version(expected) do
          []
        else
          [{tool, raw, active}]
        end
    end
  end

  defp parse_version_prefix(raw) do
    case Regex.run(Regex.compile!("^v?(\\d+(?:\\.\\d+){0,2})"), to_string(raw)) do
      [_, version] -> version
      _ -> nil
    end
  end

  defp normalize_version(version) do
    parts =
      version
      |> to_string()
      |> String.replace(Regex.compile!("^v"), "")
      |> String.split(".")
      |> Enum.map(fn part ->
        case Integer.parse(part) do
          {n, _} -> n
          :error -> 0
        end
      end)

    parts = parts ++ List.duplicate(0, 3 - length(parts))
    Enum.join(Enum.take(parts, 3), ".")
  end

  defp major_version(version), do: version |> String.split(".") |> hd()

  # ── Build checks ─────────────────────────────────────────────────────────────

  defp check_build(ctx) do
    if File.exists?(path(ctx, "mix.exs")) do
      check_deps_fetched(ctx) ++
        check_compiled(ctx) ++
        check_android_native_readiness(ctx) ++
        check_ios_native_readiness(ctx) ++
        check_android_jnilibs_16kb(ctx)
    else
      []
    end
  end

  defp check_android_native_readiness(ctx) do
    if File.dir?(path(ctx, "android")) do
      [
        check_android_rust_readiness(ctx, :beam, "doctor.build.android_rust"),
        check_android_rust_readiness(ctx, :nif, "doctor.build.android_rust_nif")
      ]
    else
      []
    end
  end

  defp check_android_jnilibs_16kb(ctx) do
    jni_dir = path(ctx, "android/app/src/main/jniLibs")

    if not File.dir?(jni_dir) do
      []
    else
      results = DalaDev.AndroidElf.scan_paths([Path.join(jni_dir, "**/*.so")])
      bad = Enum.reject(results, & &1.ok?)

      data = %{
        platform: :android,
        jni_dir: jni_dir,
        checked: length(results),
        bad: length(bad)
      }

      cond do
        results == [] ->
          []

        bad == [] ->
          [
            Diagnostic.ok(
              "doctor.build.android_16kb",
              "Android JNI libs are 16 KB ELF-aligned (#{length(results)} checked)",
              data: data
            )
          ]

        true ->
          detail = bad |> DalaDev.AndroidElf.format_scan_diagnostics() |> Enum.join("\n")

          [
            Diagnostic.error(
              "doctor.build.android_16kb",
              "Android JNI libs are not 16 KB page-size compatible (#{length(bad)} of #{length(results)})",
              detail: detail,
              remediation: Enum.uniq(Enum.map(bad, & &1.remediation)),
              data:
                Map.put(
                  data,
                  :files,
                  Enum.map(bad, &%{path: &1.path, aligns: &1.aligns, source: &1.source})
                )
            )
          ]
      end
    end
  rescue
    _ -> []
  end

  defp check_android_rust_readiness(ctx, artifact, id) do
    dala_dir =
      case load_dala_config(ctx, path(ctx, "dala.exs")) do
        {:ok, cfg} -> cfg[:dala_dir]
        _ -> nil
      end

    opts = [project_dir: ctx.cwd, artifact: artifact]

    case DalaDev.NativeBuild.AndroidRust.readiness(dala_dir, opts) do
      :ok ->
        Diagnostic.ok(
          id,
          "Android Rust #{artifact} libraries — present for required ABIs",
          data: %{platform: :android, artifact: artifact}
        )

      {:error, issue} ->
        Diagnostic.error(
          id,
          issue[:message] || "Android Rust native build prerequisite is missing",
          detail: issue[:detail] || issue[:path],
          remediation: issue[:remediation] || ["Run `mix dala.doctor --section Build`."],
          data: %{
            platform: :android,
            artifact: artifact,
            kind: issue[:kind],
            abi: issue[:abi],
            rust_target: issue[:target],
            path: issue[:path]
          }
        )
    end
  rescue
    e ->
      Diagnostic.warn(
        id,
        "Android Rust #{artifact} readiness check could not be completed",
        detail: Exception.message(e),
        remediation: [
          "Run `mix dala.build --android` to verify Android native build prerequisites."
        ],
        data: %{platform: :android, artifact: artifact}
      )
  end

  defp check_ios_native_readiness(ctx) do
    has_ios? = File.exists?(path(ctx, "ios/build.sh"))
    physical_configured? = physical_ios_configured?(ctx)

    cond do
      not macos?() ->
        []

      has_ios? or physical_configured? ->
        []
        |> maybe_add_ios_scaffold_check(ctx, has_ios?)
        |> maybe_add_ios_physical_signing_check(ctx, physical_configured?)

      true ->
        []
    end
  end

  defp maybe_add_ios_scaffold_check(acc, ctx, has_ios?) do
    cond do
      has_ios? ->
        acc ++
          [
            Diagnostic.ok(
              "doctor.build.ios_scaffold",
              "iOS build scaffold — ios/build.sh present",
              data: %{platform: :ios}
            )
          ]

      File.dir?(path(ctx, "ios")) ->
        acc ++
          [
            Diagnostic.warn(
              "doctor.build.ios_scaffold",
              "iOS scaffold exists but ios/build.sh is missing",
              detail: path(ctx, "ios/build.sh"),
              remediation: ["Run `mix dala.install` to regenerate iOS scaffold files."],
              data: %{platform: :ios}
            )
          ]

      true ->
        acc
    end
  end

  defp maybe_add_ios_physical_signing_check(acc, ctx, true) do
    case load_dala_config(ctx, path(ctx, "dala.exs")) do
      {:ok, cfg} ->
        missing =
          [:ios_team_id, :ios_sign_identity, :ios_profile_uuid]
          |> Enum.filter(fn key -> cfg[key] in [nil, ""] end)

        cond do
          missing != [] ->
            acc ++
              [
                Diagnostic.error(
                  "doctor.build.ios_signing",
                  "iOS physical signing configuration is incomplete",
                  detail: "Missing: #{Enum.map_join(missing, ", ", &to_string/1)}",
                  remediation: [
                    "Set ios_team_id, ios_sign_identity, and ios_profile_uuid in dala.exs.",
                    "Run `mix dala.provision` to inspect or provision iOS signing assets."
                  ],
                  data: %{platform: :ios, missing: Enum.map(missing, &to_string/1)}
                )
              ]

          true ->
            acc ++
              [
                Diagnostic.ok(
                  "doctor.build.ios_signing",
                  "iOS physical signing configuration — present",
                  data: %{platform: :ios}
                )
              ]
        end

      _ ->
        acc
    end
  end

  defp maybe_add_ios_physical_signing_check(acc, _ctx, false), do: acc

  defp check_deps_fetched(ctx) do
    lock_path = path(ctx, "mix.lock")
    deps_dir = path(ctx, "deps")
    deps_exists? = File.dir?(deps_dir)

    cond do
      not File.exists?(lock_path) ->
        [
          Diagnostic.warn(
            "doctor.build.deps",
            "mix deps — mix.lock not found (dependencies have never been fetched)",
            remediation: ["Run:  mix deps.get"],
            data: %{file: "mix.lock"}
          )
        ]

      true ->
        case File.read(lock_path) do
          {:error, reason} ->
            [
              Diagnostic.error(
                "doctor.build.deps",
                "mix.lock could not be read: #{format_fs_reason(reason)}",
                detail: lock_path,
                remediation: [
                  "Fix permissions on mix.lock (chmod 644 mix.lock) or delete it and run mix deps.get."
                ],
                data: %{file: "mix.lock", error: inspect(reason)}
              )
            ]

          {:ok, lock_content} ->
            case list_deps_dir(deps_dir, deps_exists?) do
              {:error, reason} ->
                [
                  Diagnostic.error(
                    "doctor.build.deps",
                    "deps/ directory could not be read: #{format_fs_reason(reason)}",
                    detail: deps_dir,
                    remediation: ["Fix permissions on deps/ or run: rm -rf deps && mix deps.get"],
                    data: %{file: "deps", error: inspect(reason)}
                  )
                ]

              {:ok, []} ->
                [
                  Diagnostic.error(
                    "doctor.build.deps",
                    "mix deps — deps/ directory is empty (dependencies not fetched)",
                    remediation: ["Run:  mix deps.get"],
                    data: %{file: "deps"}
                  )
                ]

              {:ok, fetched_dirs} ->
                locked = count_locked_deps(lock_content)
                fetched = length(fetched_dirs)

                if fetched < locked do
                  [
                    Diagnostic.warn(
                      "doctor.build.deps",
                      "mix deps — #{fetched} of #{locked} locked deps present in deps/ (may be incomplete)",
                      remediation: ["Run:  mix deps.get"],
                      data: %{fetched: fetched, locked: locked}
                    )
                  ]
                else
                  [
                    Diagnostic.ok("doctor.build.deps", "mix deps — #{fetched} deps fetched",
                      data: %{fetched: fetched, locked: locked}
                    )
                  ]
                end
            end
        end
    end
  end

  defp list_deps_dir(deps_dir, true) do
    case File.ls(deps_dir) do
      {:ok, entries} -> {:ok, entries}
      {:error, reason} -> {:error, reason}
    end
  end

  defp list_deps_dir(_deps_dir, false), do: {:ok, []}

  defp count_locked_deps(content) do
    content
    |> String.split("\n")
    |> Enum.count(&Regex.match?(Regex.compile!("^\\s+\"[^\"]+\":"), &1))
  end

  defp check_compiled(ctx) do
    build_dev = path(ctx, "_build/dev")
    lib_dir = path(ctx, "_build/dev/lib")

    cond do
      not File.dir?(build_dev) ->
        [
          Diagnostic.error(
            "doctor.build.compiled",
            "compiled — _build/dev not found (project has never been compiled)",
            remediation: ["Run:  mix deps.get && mix compile"],
            data: %{path: "_build/dev"}
          )
        ]

      true ->
        case File.ls(lib_dir) do
          {:error, :enoent} ->
            [
              Diagnostic.error(
                "doctor.build.compiled",
                "compiled — _build/dev/lib not found",
                remediation: ["Run:  mix compile"],
                data: %{path: "_build/dev/lib"}
              )
            ]

          {:error, reason} ->
            [
              Diagnostic.error(
                "doctor.build.compiled",
                "_build/dev/lib could not be read: #{format_fs_reason(reason)}",
                detail: lib_dir,
                remediation: ["Fix permissions on _build/ or run: rm -rf _build && mix compile"],
                data: %{path: "_build/dev/lib", error: inspect(reason)}
              )
            ]

          {:ok, libs} ->
            beam_dirs =
              libs
              |> Enum.map(&Path.join(lib_dir, "#{&1}/ebin"))
              |> Enum.filter(&File.dir?/1)
              |> Enum.filter(fn dir ->
                case File.ls(dir) do
                  {:ok, files} -> Enum.any?(files, &String.ends_with?(&1, ".beam"))
                  _ -> false
                end
              end)

            if beam_dirs == [] do
              [
                Diagnostic.error(
                  "doctor.build.compiled",
                  "compiled — _build/dev/lib has no compiled BEAMs (nothing to push to devices)",
                  remediation: ["Run:  mix compile"],
                  data: %{path: "_build/dev/lib"}
                )
              ]
            else
              total_beams =
                Enum.reduce(beam_dirs, 0, fn dir, acc ->
                  case File.ls(dir) do
                    {:ok, files} -> acc + Enum.count(files, &String.ends_with?(&1, ".beam"))
                    _ -> acc
                  end
                end)

              [
                Diagnostic.ok(
                  "doctor.build.compiled",
                  "compiled — #{total_beams} BEAMs in #{length(beam_dirs)} lib(s)",
                  data: %{beams: total_beams, libs: length(beam_dirs)}
                )
              ]
            end
        end
    end
  end

  # ── OTP cache checks ─────────────────────────────────────────────────────────

  defp check_otp_cache(ctx) do
    android =
      check_otp_dir(
        "Android",
        OtpDownloader.android_otp_dir(),
        "doctor.otp_cache.android",
        :android
      )

    android_arm32 =
      (fn ->
         dir = OtpDownloader.android_otp_dir("armeabi-v7a")

         if File.dir?(dir) do
           [check_otp_dir("Android arm32", dir, "doctor.otp_cache.android_arm32", :android)]
         else
           []
         end
       end).()

    ios =
      if macos?() do
        sim =
          check_otp_dir(
            "iOS simulator",
            OtpDownloader.ios_sim_otp_dir(),
            "doctor.otp_cache.ios_sim",
            :ios_sim
          )

        device_dir = OtpDownloader.ios_device_otp_dir()

        device_checks =
          if physical_ios_configured?(ctx) or File.dir?(device_dir) do
            [
              check_otp_dir(
                "iOS device",
                device_dir,
                "doctor.otp_cache.ios_device",
                :ios_device
              )
            ]
          else
            []
          end

        [sim | device_checks]
      else
        []
      end

    [android] ++ android_arm32 ++ ios
  end

  defp physical_ios_configured?(ctx) do
    case load_dala_config(ctx, path(ctx, "dala.exs")) do
      {:ok, cfg} ->
        Enum.any?(
          [:ios_team_id, :ios_sign_identity, :ios_profile_uuid, :ios_epmd_build_src],
          fn key -> cfg[key] not in [nil, ""] end
        )

      _ ->
        false
    end
  end

  defp check_otp_dir(label, dir, id, platform) do
    name = Path.basename(dir)
    data = %{cache_dir: dir, cache_name: name, platform: platform}

    cond do
      not File.dir?(dir) ->
        Diagnostic.error(
          id,
          "OTP #{label} — not downloaded (expected at #{dir})",
          detail: "Expected a cached runtime directory containing erts-*",
          remediation: [
            "Run:  mix dala.install",
            "mix dala.deploy --native also downloads automatically"
          ],
          data: data
        )

      Path.wildcard(Path.join(dir, "erts-*")) == [] ->
        Diagnostic.error(
          id,
          "OTP #{label} — directory exists but no erts-* found (extraction was incomplete)",
          detail: dir,
          remediation: [
            "Remove the stale directory and re-download:",
            "rm -rf #{dir}",
            "mix dala.install"
          ],
          data: data
        )

      platform == :ios_device and not OtpDownloader.ios_device_extras_present?(dir) ->
        Diagnostic.error(
          id,
          "OTP #{label} — cache is missing required EPMD sources for physical iOS builds",
          detail:
            "Expected under #{dir}: erts/epmd/src/epmd.c, epmd_srv.c, epmd_cli.c, epmd.h, epmd_int.h",
          remediation: [
            "Remove the stale directory and re-download:",
            "rm -rf #{dir}",
            "mix dala.install"
          ],
          data: data
        )

      true ->
        case OtpDownloader.validate_otp_dir(dir, name) do
          :ok ->
            erts =
              dir |> Path.join("erts-*") |> Path.wildcard() |> List.first() |> Path.basename()

            Diagnostic.ok(id, "OTP #{label} — #{name} (#{erts})", data: data)

          {:error, reason} ->
            Diagnostic.error(
              id,
              "OTP #{label} — cache is invalid",
              detail: reason,
              remediation: [
                "Remove the stale directory and re-provision:",
                "rm -rf #{dir}",
                "mix dala.install",
                "or `mix dala.otp build --target <android-arm64|android-arm32> --otp-source <otp>`"
              ],
              data: Map.put(data, :validation_error, reason)
            )
        end
    end
  end

  # ── Device checks ────────────────────────────────────────────────────────────

  defp check_devices(ctx) do
    android =
      if :android in (ctx.platforms || [:android, :ios, :ios_sim, :ios_device]) do
        check_android_devices(ctx)
      else
        []
      end

    ios =
      if macos?() and
           Enum.any?(ctx.platforms || [:ios], &(&1 in [:ios, :ios_sim, :ios_device])) do
        check_ios_simulators(ctx)
      else
        []
      end

    android ++ ios
  end

  defp check_android_devices(ctx) do
    case find_exe(ctx, "adb") do
      nil ->
        []

      _ ->
        result = sys_cmd(ctx, "adb", ["devices", "-l"])

        case result do
          {out, 0} ->
            lines =
              out
              |> String.split("\n")
              |> Enum.drop(1)
              |> Enum.reject(&(&1 == ""))

            authorized = Enum.filter(lines, &(&1 =~ Regex.compile!("[\\t,\\s]device\\s")))
            unauthorized = Enum.filter(lines, &(&1 =~ "\tunauthorized"))
            offline = Enum.filter(lines, &(&1 =~ "\toffline"))

            summary_diag =
              if authorized == [] do
                Diagnostic.warn(
                  "doctor.devices.android",
                  "Android devices — none authorized",
                  remediation: [
                    "Connect a device via USB (enable USB Debugging) or start an emulator.",
                    "See: https://developer.android.com/studio/debug/dev-options"
                  ],
                  data: Map.put(cmd_data("adb devices -l", [], result), :platform, :android)
                )
              else
                names =
                  Enum.map_join(authorized, ", ", fn line ->
                    serial = line |> String.split() |> hd()

                    model =
                      case Regex.run(Regex.compile!("model:(\\S+)"), line) do
                        [_, m] -> String.replace(m, "_", " ")
                        nil -> serial
                      end

                    "#{model} (#{serial})"
                  end)

                Diagnostic.ok("doctor.devices.android", "Android devices — #{names}",
                  data:
                    Map.merge(cmd_data("adb devices -l", [], result), %{
                      platform: :android,
                      authorized: length(authorized)
                    })
                )
              end

            unauthorized_diags =
              Enum.map(unauthorized, fn line ->
                serial = line |> String.split() |> hd()

                Diagnostic.warn(
                  "doctor.devices.android.unauthorized",
                  "Android device #{serial} — unauthorized (USB debugging prompt not accepted)",
                  remediation: [
                    "On the device: check for an 'Allow USB debugging?' dialog and tap Allow.",
                    "If it doesn't appear, disconnect and reconnect the USB cable."
                  ],
                  data: %{platform: :android, serial: serial}
                )
              end)

            offline_diags =
              Enum.map(offline, fn line ->
                serial = line |> String.split() |> hd()

                Diagnostic.warn(
                  "doctor.devices.android.offline",
                  "Android device #{serial} — offline (adb can see the device but cannot communicate)",
                  remediation: ["Try: adb disconnect && adb kill-server && adb devices"],
                  data: %{platform: :android, serial: serial}
                )
              end)

            [summary_diag | unauthorized_diags ++ offline_diags]

          {out, rc} ->
            [
              Diagnostic.error(
                "doctor.devices.android",
                "Android devices — adb devices failed (exit #{rc}): #{String.trim(out)}",
                detail: cmd_detail("adb devices -l failed", result),
                remediation: ["Check adb is working: adb devices"],
                data: Map.put(cmd_data("adb devices -l", [], result), :platform, :android)
              )
            ]
        end
    end
  end

  defp check_ios_simulators(ctx) do
    case find_exe(ctx, "xcrun") do
      nil ->
        []

      _ ->
        result = sys_cmd(ctx, "xcrun", ["simctl", "list", "devices", "booted", "--json"])

        case result do
          {out, 0} ->
            booted =
              case Jason.decode(out) do
                {:ok, %{"devices" => devs}} ->
                  devs
                  |> Map.values()
                  |> List.flatten()
                  |> Enum.filter(&(&1["state"] == "Booted"))

                _ ->
                  []
              end

            if booted == [] do
              [
                Diagnostic.warn(
                  "doctor.devices.ios_simulator",
                  "iOS simulator — none booted",
                  remediation: [
                    "Open Simulator.app, or boot one from the command line:",
                    "xcrun simctl list devices available   # find a UDID",
                    "xcrun simctl boot <UDID>"
                  ],
                  data: Map.put(cmd_data("xcrun simctl ...", [], result), :platform, :ios_sim)
                )
              ]
            else
              names = Enum.map_join(booted, ", ", &"#{&1["name"]} (#{&1["udid"]})")

              [
                Diagnostic.ok("doctor.devices.ios_simulator", "iOS simulator — #{names}",
                  data:
                    Map.merge(cmd_data("xcrun simctl ...", [], result), %{
                      platform: :ios_sim,
                      count: length(booted)
                    })
                )
              ]
            end

          other ->
            [
              Diagnostic.warn(
                "doctor.devices.ios_simulator",
                "iOS simulator — xcrun simctl failed (cannot list simulators)",
                detail: cmd_detail("xcrun simctl failed", other),
                remediation: ["Verify Xcode command-line tools: xcrun simctl list devices"],
                data: Map.put(cmd_data("xcrun simctl ...", [], other), :platform, :ios_sim)
              )
            ]
        end
    end
  rescue
    e ->
      [
        Diagnostic.warn(
          "doctor.devices.ios_simulator",
          "iOS simulator — could not query simulators",
          detail: Exception.message(e),
          remediation: ["Verify Xcode command-line tools: xcrun simctl list devices"],
          data: %{platform: :ios_sim}
        )
      ]
  end

  # ── Environment checks ───────────────────────────────────────────────────────

  defp check_environment(ctx) do
    [check_port_4200(ctx), check_version_drift()]
  end

  defp check_port_4200(ctx) do
    result = sys_cmd(ctx, "lsof", ["-i", ":4200", "-sTCP:LISTEN"])

    case result do
      {output, 0} ->
        pids =
          output
          |> String.split("\n")
          |> Enum.drop(1)
          |> Enum.map(&(&1 |> String.split() |> Enum.at(1)))
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()

        if pids == [] do
          Diagnostic.ok("doctor.environment.port_4200", "Port 4200 — free",
            data: cmd_data("lsof -i :4200 -sTCP:LISTEN", [], result)
          )
        else
          Diagnostic.warn(
            "doctor.environment.port_4200",
            "Port 4200 — in use by PID(s): #{Enum.join(pids, ", ")} — a squatter blocks new Dala LV apps from binding",
            remediation: [
              "Force-stop the app holding the port, e.g.:",
              "adb shell am force-stop <package>   (Android)",
              "xcrun simctl terminate booted <bundle-id>   (iOS simulator)"
            ],
            data: Map.merge(cmd_data("lsof -i :4200 -sTCP:LISTEN", [], result), %{pids: pids})
          )
        end

      _ ->
        Diagnostic.ok("doctor.environment.port_4200", "Port 4200 — free")
    end
  end

  defp check_version_drift do
    dala_version = loaded_app_version(:dala)
    dala_dev_version = loaded_app_version(:dala_dev)

    if is_nil(dala_version) do
      Diagnostic.ok(
        "doctor.environment.version_alignment",
        "Version alignment — dala not loaded (standalone dala_dev dev)"
      )
    else
      Diagnostic.ok(
        "doctor.environment.version_alignment",
        "Version alignment — dala #{dala_version} / dala_dev #{dala_dev_version}",
        data: %{dala: dala_version, dala_dev: dala_dev_version}
      )
    end
  end

  defp loaded_app_version(app) do
    case :application.get_key(app, :vsn) do
      {:ok, vsn} -> to_string(vsn)
      _ -> nil
    end
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp normalize_result({out, rc}), do: {to_string(out || ""), rc}
  defp normalize_result(_), do: {"", 1}

  defp format_fs_reason(:enoent), do: "no such file or directory"
  defp format_fs_reason(:eacces), do: "permission denied"
  defp format_fs_reason(:eisdir), do: "is a directory"
  defp format_fs_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_fs_reason(reason), do: inspect(reason)

  defp macos?, do: match?({:unix, :darwin}, :os.type())
end
