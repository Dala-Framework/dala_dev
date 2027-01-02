defmodule DalaDev.NativeBuild.AndroidRust do
  @moduledoc false

  alias DalaDev.{Evidence, Output}

  # Default ABIs required for device builds. x86/x86_64 are supported via --abis
  # (e.g. for emulator targets) but not required by default.
  @required_abis ["arm64-v8a", "armeabi-v7a"]

  @abi_targets %{
    "arm64-v8a" => "aarch64-linux-android",
    "armeabi-v7a" => "armv7-linux-androideabi",
    "x86_64" => "x86_64-linux-android",
    "x86" => "i686-linux-android"
  }

  @type issue :: %{
          kind: atom(),
          abi: String.t() | nil,
          target: String.t() | nil,
          path: String.t() | nil,
          message: String.t(),
          remediation: [String.t()]
        }

  @spec required_abis() :: [String.t()]
  def required_abis, do: @required_abis

  @spec abi_to_rust_target(String.t()) :: String.t() | nil
  def abi_to_rust_target(abi), do: Map.get(@abi_targets, abi)

  @spec rust_source_dir(String.t()) :: String.t()
  def rust_source_dir(dala_dir) when is_binary(dala_dir) do
    Path.join([Path.expand(dala_dir), "android", "jni", "rust"])
  end

  @spec lib_path(String.t(), String.t()) :: String.t() | nil
  def lib_path(dala_dir, abi), do: lib_path(dala_dir, abi, :beam)

  @spec lib_path(String.t(), String.t(), :beam | :nif) :: String.t() | nil
  def lib_path(dala_dir, abi, artifact)
      when is_binary(dala_dir) and is_binary(abi) and artifact in [:beam, :nif] do
    case abi_to_rust_target(abi) do
      nil ->
        nil

      target ->
        case artifact do
          :beam ->
            Path.join([Path.expand(dala_dir), "target", target, "release", "libdala_beam.a"])

          :nif ->
            Path.join([Path.expand(dala_dir), "target", target, "release", "libdala_nif.a"])
        end
    end
  end

  @spec library_status(String.t(), [String.t()]) :: [map()]
  def library_status(dala_dir, abis \\ @required_abis), do: library_status(dala_dir, abis, :beam)

  @spec library_status(String.t(), [String.t()], :beam | :nif) :: [map()]
  def library_status(dala_dir, abis, artifact)
      when is_binary(dala_dir) and is_list(abis) and artifact in [:beam, :nif] do
    Enum.map(abis, fn abi ->
      path = lib_path(dala_dir, abi, artifact)

      %{
        abi: abi,
        target: abi_to_rust_target(abi),
        path: path,
        present?: is_binary(path) and File.exists?(path),
        artifact: artifact
      }
    end)
  end

  @spec missing_libraries(String.t(), [String.t()]) :: [map()]
  def missing_libraries(dala_dir, abis \\ @required_abis),
    do: missing_libraries(dala_dir, abis, :beam)

  @spec missing_libraries(String.t(), [String.t()], :beam | :nif) :: [map()]
  def missing_libraries(dala_dir, abis, artifact) do
    dala_dir
    |> library_status(abis, artifact)
    |> Enum.reject(& &1.present?)
  end

  @doc """
  Checks whether Android Rust libraries are ready or can be built.

  Unlike `ensure/2`, this does not build missing libraries.
  """
  @spec readiness(String.t() | nil, keyword()) :: :ok | {:error, issue()}
  def readiness(dala_dir, opts \\ [])

  def readiness(dala_dir, _opts) when not is_binary(dala_dir) or dala_dir == "" do
    ensure(dala_dir, [])
  end

  def readiness(dala_dir, opts) do
    abis = Keyword.get(opts, :abis, @required_abis)
    artifact = Keyword.get(opts, :artifact, :beam)
    missing = missing_libraries(dala_dir, abis, artifact)

    cond do
      missing == [] ->
        :ok

      true ->
        first = hd(missing)

        with :ok <- validate_source_dir(dala_dir, missing, artifact),
             :ok <- validate_targets(missing),
             {:ok, _cargo} <- with_missing_context(resolve_cargo(opts), first),
             {:ok, _ndk_home} <- with_missing_context(resolve_ndk_home(opts), first),
             :ok <- with_missing_context(ensure_rust_targets_installed(missing, opts), first) do
          {:error,
           %{
             kind: :missing_library,
             abi: first.abi,
             target: first.target,
             path: first.path,
             artifact: artifact,
             message:
               "Dala Android Rust library missing for #{first.abi} (#{first.target}); build prerequisites are available",
             remediation: missing_remediation(dala_dir, artifact, first.abi)
           }}
        end
    end
  end

  @spec ensure(String.t() | nil, keyword()) :: :ok | {:error, issue()}
  def ensure(dala_dir, opts \\ [])

  def ensure(dala_dir, _opts) when not is_binary(dala_dir) or dala_dir == "" do
    {:error,
     %{
       kind: :missing_dala_dir,
       abi: nil,
       target: nil,
       path: nil,
       message: "Dala source directory is not configured (dala_dir is missing)",
       remediation: [
         "Set `dala_dir` in dala.exs to your Dala checkout (for example deps/dala).",
         "Run `mix dala.doctor --section Build` to verify project configuration."
       ]
     }}
  end

  def ensure(dala_dir, opts) do
    abis = Keyword.get(opts, :abis, @required_abis)
    artifact = Keyword.get(opts, :artifact, :beam)
    missing = missing_libraries(dala_dir, abis, artifact)

    cond do
      missing == [] ->
        :ok

      true ->
        first = hd(missing)

        with :ok <- validate_source_dir(dala_dir, missing, artifact),
             :ok <- validate_targets(missing),
             {:ok, cargo} <- with_missing_context(resolve_cargo(opts), first),
             {:ok, ndk_home} <- with_missing_context(resolve_ndk_home(opts), first),
             :ok <- with_missing_context(ensure_rust_targets_installed(missing, opts), first) do
          build_missing(dala_dir, missing, cargo, ndk_home, artifact, opts)
        end
    end
  end

  defp with_missing_context(:ok, _first), do: :ok
  defp with_missing_context({:ok, value}, _first), do: {:ok, value}

  defp with_missing_context({:error, issue}, first) do
    {:error,
     issue
     |> Map.put(:abi, issue[:abi] || first.abi)
     |> Map.put(:target, issue[:target] || first.target)
     |> Map.put(:path, issue[:path] || first.path)}
  end

  defp validate_source_dir(dala_dir, missing, :beam) do
    src = rust_source_dir(dala_dir)

    cond do
      File.dir?(src) ->
        :ok

      true ->
        first = hd(missing)
        script = Path.join(src, "build_android.sh")

        {:error,
         %{
           kind: :missing_source,
           abi: first.abi,
           target: first.target,
           path: first.path,
           artifact: :beam,
           message: "Dala Rust Android source was not found at #{src}",
           remediation: [
             "Ensure `dala_dir` in dala.exs points to a Dala checkout that contains android/jni/rust (current: #{Path.expand(dala_dir)}).",
             "If using deps, run `mix deps.get` and verify deps/dala is present.",
             "Manual build command (once source is present): `cd #{src} && ./build_android.sh`"
           ],
           detail: "Expected build script: #{script}"
         }}
    end
  end

  defp validate_source_dir(dala_dir, missing, :nif) do
    manifest = nif_manifest_path(dala_dir)

    cond do
      File.exists?(manifest) ->
        :ok

      true ->
        first = hd(missing)

        {:error,
         %{
           kind: :missing_source,
           abi: first.abi,
           target: first.target,
           path: first.path,
           artifact: :nif,
           message: "Dala NIF Rust source was not found at #{manifest}",
           remediation: [
             "Ensure `dala_dir` in dala.exs points to a Dala checkout that contains native/dala_nif (current: #{Path.expand(dala_dir)}).",
             "If using deps, run `mix deps.get` and verify deps/dala is present.",
             "Manual build command (once source is present): `cd #{Path.expand(dala_dir)} && cargo build --manifest-path native/dala_nif/Cargo.toml --target <android-target> --release --lib`"
           ],
           detail: "Expected manifest: #{manifest}"
         }}
    end
  end

  defp missing_remediation(dala_dir, :beam, abi) do
    target =
      if(is_binary(abi),
        do: abi_to_rust_target(abi) || "aarch64-linux-android",
        else: "aarch64-linux-android"
      )

    abi_label = if(is_binary(abi), do: " for #{abi} (#{target})", else: "")

    [
      "Run `mix dala.prebuild --android` to prebuild missing Android Rust libraries#{abi_label}.",
      "Or run `mix dala.build --android` / `mix dala.deploy --native --android` (they prebuild automatically).",
      "Or run manually: `cd #{Path.expand(dala_dir)} && CARGO_TARGET_DIR=target cargo build --manifest-path android/jni/rust/Cargo.toml --target #{target} --release`"
    ]
  end

  defp missing_remediation(dala_dir, :nif, abi) do
    target =
      if(is_binary(abi),
        do: abi_to_rust_target(abi) || "aarch64-linux-android",
        else: "aarch64-linux-android"
      )

    abi_label = if(is_binary(abi), do: " for #{abi} (#{target})", else: "")

    [
      "Run `mix dala.prebuild --android` to prebuild missing Android Rust libraries#{abi_label}.",
      "Or run `mix dala.deploy --native --android` (prebuild runs automatically before Gradle).",
      "Or run manually: `cd #{Path.expand(dala_dir)} && cargo build --manifest-path native/dala_nif/Cargo.toml --target #{target} --release --lib`"
    ]
  end

  @spec nif_manifest_path(String.t()) :: String.t()
  def nif_manifest_path(dala_dir) when is_binary(dala_dir) do
    Path.join([Path.expand(dala_dir), "native", "dala_nif", "Cargo.toml"])
  end

  defp validate_targets(missing) do
    case Enum.find(missing, &is_nil(&1.target)) do
      nil ->
        :ok

      bad ->
        {:error,
         %{
           kind: :unsupported_abi,
           abi: bad.abi,
           target: nil,
           path: bad.path,
           message: "Unsupported Android ABI #{inspect(bad.abi)} for Dala Rust build",
           remediation: [
             "Use a supported Android ABI (arm64-v8a or armeabi-v7a) or build the required Rust library manually."
           ]
         }}
    end
  end

  defp resolve_cargo(opts) do
    cargo =
      if Keyword.has_key?(opts, :cargo) do
        Keyword.get(opts, :cargo)
      else
        System.find_executable("cargo")
      end

    if is_binary(cargo) and cargo != "" do
      {:ok, cargo}
    else
      {:error,
       %{
         kind: :missing_cargo,
         abi: nil,
         target: nil,
         path: nil,
         message:
           "Rust cargo toolchain is missing; cannot build missing Dala Android Rust library",
         remediation: [
           "Install Rust (https://rustup.rs) and ensure `cargo` is on PATH.",
           "Then rerun `mix dala.prebuild --android` (or `mix dala.deploy --native --android`)."
         ]
       }}
    end
  end

  defp resolve_ndk_home(opts) do
    explicit =
      if Keyword.has_key?(opts, :ndk_home) do
        Keyword.get(opts, :ndk_home)
      else
        System.get_env("ANDROID_NDK_HOME")
      end

    cond do
      is_binary(explicit) and File.dir?(explicit) ->
        {:ok, explicit}

      is_binary(explicit) and explicit != "" ->
        {:error, ndk_missing_issue(explicit)}

      true ->
        sdk_dir =
          Keyword.get(opts, :sdk_dir) ||
            System.get_env("ANDROID_HOME") ||
            System.get_env("ANDROID_SDK_ROOT") ||
            sdk_dir_from_project(opts)

        case discover_ndk(sdk_dir) do
          {:ok, ndk} -> {:ok, ndk}
          :error -> {:error, ndk_missing_issue(sdk_dir)}
        end
    end
  end

  defp sdk_dir_from_project(opts) do
    case Keyword.get(opts, :project_dir) do
      dir when is_binary(dir) ->
        case DalaDev.Build.Config.read_sdk_dir(dir) do
          {:ok, sdk} -> sdk
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp discover_ndk(nil), do: :error
  defp discover_ndk(""), do: :error

  defp discover_ndk(sdk_dir) do
    ndk_root = Path.join(Path.expand(sdk_dir), "ndk")

    if File.dir?(ndk_root) do
      ndk_root
      |> File.ls!()
      |> Enum.sort(:desc)
      |> Enum.map(&Path.join(ndk_root, &1))
      |> Enum.find(&File.dir?/1)
      |> case do
        nil -> :error
        path -> {:ok, path}
      end
    else
      :error
    end
  rescue
    _ -> :error
  end

  defp ndk_missing_issue(detail_path) do
    %{
      kind: :missing_ndk,
      abi: nil,
      target: nil,
      path: nil,
      message: "Android NDK is missing; cannot build missing Dala Android Rust library",
      remediation: [
        "Install Android NDK via Android Studio SDK Manager (NDK Side by side).",
        "Set ANDROID_NDK_HOME or ANDROID_HOME/ANDROID_SDK_ROOT so the NDK can be found.",
        "Then rerun `mix dala.prebuild --android` (or `mix dala.deploy --native --android`)."
      ],
      detail:
        if(is_binary(detail_path) and detail_path != "",
          do: "NDK lookup did not find a valid NDK from: #{detail_path}",
          else: "NDK lookup did not find ANDROID_NDK_HOME/ANDROID_HOME/ANDROID_SDK_ROOT."
        )
    }
  end

  defp ensure_rust_targets_installed(missing, opts) do
    # Do not auto-install targets; report an actionable command.
    # We check via `rustup target list --installed` when rustup is available.
    rustup =
      if Keyword.has_key?(opts, :rustup) do
        Keyword.get(opts, :rustup)
      else
        System.find_executable("rustup")
      end

    targets = missing |> Enum.map(& &1.target) |> Enum.uniq()

    cond do
      not is_binary(rustup) or rustup == "" ->
        # Can't verify; let cargo attempt and fail with classifier-friendly output.
        :ok

      true ->
        case Evidence.run(
               rustup,
               ["target", "list", "--installed"],
               evidence_opts(opts, stage: :rust_preflight, label: "rustup-target-list")
             ) do
          %Evidence.Result{ok: true, output: out} ->
            installed = out |> String.split("\n") |> Enum.map(&String.trim/1) |> MapSet.new()
            missing_targets = Enum.reject(targets, &MapSet.member?(installed, &1))

            if missing_targets == [] do
              :ok
            else
              install_cmd = "rustup target add " <> Enum.join(missing_targets, " ")

              {:error,
               %{
                 kind: :missing_rust_target,
                 abi: nil,
                 target: Enum.join(missing_targets, ","),
                 path: nil,
                 message: "Rust Android target(s) missing: #{Enum.join(missing_targets, ", ")}",
                 remediation: [
                   "Install the missing Rust target(s): `#{install_cmd}`.",
                   "Then rerun `mix dala.prebuild --android` (or `mix dala.deploy --native --android`)."
                 ]
               }}
            end

          _ ->
            # If we cannot list targets, don't block here; cargo build will report clearly.
            :ok
        end
    end
  end

  defp build_missing(dala_dir, missing, cargo, ndk_home, artifact, opts) do
    host = ndk_host()

    Enum.reduce_while(missing, :ok, fn item, :ok ->
      target = item.target

      case resolve_ndk_linker(ndk_home, host, target) do
        {:ok, linker} ->
          case run_cargo_build(cargo, dala_dir, target, linker, item, artifact, opts) do
            :ok -> {:cont, :ok}
            {:error, _} = err -> {:halt, err}
          end

        {:error, issue} ->
          {:halt, {:error, Map.merge(issue, %{abi: item.abi, target: target, path: item.path})}}
      end
    end)
  end

  defp run_cargo_build(cargo, dala_dir, target, linker, item, artifact, opts) do
    {args, cwd, extra_env, label} = cargo_build_spec(dala_dir, target, artifact)

    env =
      [
        {"CARGO_TARGET_#{cargo_target_env(target)}_LINKER", linker},
        {"RUSTFLAGS", rustflags()}
      ] ++ extra_env ++ Keyword.get(opts, :extra_env, [])

    Output.info(
      "  Building missing Dala Android Rust library (#{item.abi} -> #{target}, #{artifact})..."
    )

    result =
      Evidence.run(
        cargo,
        args,
        evidence_opts(opts,
          stage: :rust_build,
          label: label,
          cd: cwd,
          env: env,
          stderr_to_stdout: true
        )
      )

    if result.ok and is_binary(item.path) and File.exists?(item.path) do
      :ok
    else
      detail =
        cond do
          result.ok -> "cargo build exited 0 but expected library was not produced: #{item.path}"
          true -> Evidence.bounded_tail(result.output || "")
        end

      {:error,
       %{
         kind: :rust_build_failed,
         abi: item.abi,
         target: target,
         path: item.path,
         artifact: artifact,
         message: "Failed to build Dala Android Rust library for #{item.abi} (#{target})",
         remediation:
           rust_build_remediation(result.output || "", target, dala_dir, artifact) ++
             ["Inspect the full log: #{result.log_path || "(no log path)"}"],
         detail: detail,
         log_path: result.log_path,
         excerpt: Evidence.bounded_tail(result.output || ""),
         exit_code: result.exit_code,
         command: result.display
       }}
    end
  end

  defp cargo_build_spec(dala_dir, target, :beam) do
    manifest = Path.join([rust_source_dir(dala_dir), "Cargo.toml"])

    {
      ["build", "--manifest-path", manifest, "--target", target, "--release"],
      Path.expand(dala_dir),
      [{"CARGO_TARGET_DIR", Path.join([Path.expand(dala_dir), "target"])}],
      "android-rust-beam-#{target}"
    }
  end

  defp cargo_build_spec(dala_dir, target, :nif) do
    manifest = nif_manifest_path(dala_dir)

    {
      ["build", "--manifest-path", manifest, "--target", target, "--release", "--lib"],
      Path.expand(dala_dir),
      [{"CARGO_TARGET_DIR", Path.join([Path.expand(dala_dir), "target"])}],
      "android-rust-nif-#{target}"
    }
  end

  defp rust_build_remediation(output, target, dala_dir, artifact) do
    down = String.downcase(output || "")

    manual =
      case artifact do
        :beam ->
          "cd #{Path.expand(dala_dir)} && CARGO_TARGET_DIR=target cargo build --manifest-path android/jni/rust/Cargo.toml --target #{target} --release"

        :nif ->
          "cd #{Path.expand(dala_dir)} && CARGO_TARGET_DIR=target cargo build --manifest-path native/dala_nif/Cargo.toml --target #{target} --release --lib"
      end

    base = [
      "Ensure Rust Android target is installed: `rustup target add #{target}`.",
      "Ensure Android NDK is installed and ANDROID_NDK_HOME/ANDROID_HOME is set.",
      "Manual build command: `#{manual}`"
    ]

    cond do
      String.contains?(down, "no such file or directory") and String.contains?(down, "cargo") ->
        ["Install Rust (https://rustup.rs) and ensure `cargo` is on PATH." | base]

      String.contains?(down, "linker") and String.contains?(down, "not found") ->
        ["Install/fix Android NDK; the NDK clang linker for #{target} was not found." | base]

      true ->
        base
    end
    |> Enum.uniq()
  end

  defp cargo_target_env(target), do: target |> String.upcase() |> String.replace("-", "_")

  defp rustflags do
    page = System.get_env("DALA_ANDROID_MAX_PAGE_SIZE") || "16384"

    [
      "-C link-arg=-Wl,-z,max-page-size=#{page}",
      "-C link-arg=-Wl,-z,common-page-size=#{page}"
    ]
    |> Enum.join(" ")
  end

  defp ndk_host do
    case :os.type() do
      {:unix, :darwin} -> "darwin-x86_64"
      {:unix, :linux} -> "linux-x86_64"
      _ -> "linux-x86_64"
    end
  end

  # NDK clang binary prefix differs from the Rust target triple for 32-bit ARM.
  defp ndk_clang_prefix("armv7-linux-androideabi"), do: "armv7a-linux-androideabi"
  defp ndk_clang_prefix(target), do: target

  defp resolve_ndk_linker(ndk_home, host, target) do
    bin_dir = Path.join([ndk_home, "toolchains", "llvm", "prebuilt", host, "bin"])
    prefix = ndk_clang_prefix(target)
    exact = Path.join(bin_dir, "#{prefix}-clang")

    cond do
      File.exists?(exact) ->
        {:ok, exact}

      File.dir?(bin_dir) ->
        bin_dir
        |> File.ls!()
        |> Enum.filter(&Regex.match?(~r/^#{Regex.escape(prefix)}\d+-clang$/, &1))
        |> Enum.sort_by(&linker_api_level/1)
        |> List.first()
        |> case do
          nil ->
            {:error,
             %{
               kind: :missing_ndk_linker,
               abi: nil,
               target: target,
               path: nil,
               message: "Android NDK linker not found for #{target}",
               remediation: [
                 "Install a complete Android NDK and ensure it contains a #{prefix}<api>-clang linker.",
                 "Set ANDROID_NDK_HOME to a valid NDK path, then rerun `mix dala.deploy --native --android`."
               ],
               detail: "Looked in: #{bin_dir}"
             }}

          name ->
            {:ok, Path.join(bin_dir, name)}
        end

      true ->
        {:error,
         %{
           kind: :missing_ndk_linker,
           abi: nil,
           target: target,
           path: nil,
           message: "Android NDK toolchain bin directory not found",
           remediation: [
             "Install a complete Android NDK (toolchains/llvm/prebuilt/#{host}/bin missing).",
             "Set ANDROID_NDK_HOME to a valid NDK path, then rerun `mix dala.deploy --native --android`."
           ],
           detail: "Expected bin dir: #{bin_dir}"
         }}
    end
  rescue
    _ -> {:error, ndk_missing_issue(ndk_home)}
  end

  defp linker_api_level(name) do
    case Regex.run(~r/(\d+)-clang$/, name) do
      [_, n] -> String.to_integer(n)
      _ -> 999
    end
  end

  defp evidence_opts(opts, extra) do
    base =
      opts
      |> Keyword.take([:exec, :log_dir])
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)

    Keyword.merge(base, extra)
  end
end
