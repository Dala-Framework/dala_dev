defmodule DalaDev.NativeBuild.FailureClassifier do
  @moduledoc false

  alias DalaDev.Evidence

  @resource_error_regex DalaDev.Utils.compile_regex("error:\\s+resource\\s+([^\\s(]+)")

  @type classified :: %{
          summary: String.t(),
          remediation: [String.t()],
          detail: String.t() | nil,
          data: map()
        }

  @spec classify(:android | :ios, atom(), Evidence.Result.t(), map()) :: classified()
  def classify(platform, stage, %Evidence.Result{} = result, context \\ %{}) do
    case platform do
      :android -> classify_android(stage, result, context)
      :ios -> classify_ios(stage, result, context)
    end
  end

  @spec classify_android(atom(), Evidence.Result.t(), map()) :: classified()
  def classify_android(stage, %Evidence.Result{} = result, context) do
    output = result.output || ""
    down = String.downcase(output)

    cond do
      result.error == :missing_executable ->
        missing_tool("android", stage, result, context)

      sdk_problem?(down, output) ->
        %{
          summary:
            android_summary(stage, context, "Android SDK configuration is missing or invalid"),
          remediation: sdk_remediation(output),
          detail: nil,
          data: %{cause: "android_sdk"}
        }

      java_problem?(down) ->
        %{
          summary: android_summary(stage, context, "Java/JDK is missing or incompatible"),
          remediation: [
            "Install a supported OpenJDK (17 or 21 LTS recommended for current Android Gradle Plugin).",
            "Set JAVA_HOME to that JDK and rerun `mix dala.deploy --native`.",
            "Run `mix dala.doctor --section Tools` to confirm Java is detected."
          ],
          detail: nil,
          data: %{cause: "java"}
        }

      rust_android_problem?(down, output) ->
        %{
          summary: android_summary(stage, context, rust_android_summary(down, output)),
          remediation: rust_android_remediation(down, output, result, context),
          detail: rust_android_detail(output),
          data: %{cause: "rust_android"}
        }

      resource_linking_problem?(down) ->
        resource_linking_classification(stage, result, context, output)

      gradle_problem?(stage, down) ->
        %{
          summary: android_summary(stage, context, "Gradle build failed"),
          remediation: [
            "Inspect the full log for the first Gradle/Kotlin error.",
            rerun_command(result, context),
            "If this is a local environment issue, run `mix dala.doctor --section Build`."
          ],
          detail: nil,
          data: %{cause: "gradle"}
        }

      apk_install_problem?(stage, down, output) ->
        %{
          summary: android_summary(stage, context, "APK install failed"),
          remediation: [
            "Confirm the device is connected and unlocked (`adb devices`).",
            "If the package signature changed, uninstall the old app or use a matching signing key.",
            rerun_command(result, context)
          ],
          detail: apk_install_detail(output),
          data: %{cause: "apk_install"}
        }

      true ->
        generic("android", stage, result, context)
    end
  end

  @spec classify_ios(atom(), Evidence.Result.t(), map()) :: classified()
  def classify_ios(stage, %Evidence.Result{} = result, context) do
    output = result.output || ""
    down = String.downcase(output)

    cond do
      result.error == :missing_executable ->
        missing_tool("ios", stage, result, context)

      true ->
        case DalaDev.Provision.diagnose_xcodebuild_failure(output) do
          {label, snippet, hint} ->
            %{
              summary: ios_summary(stage, context, label),
              remediation:
                hint |> String.split("\n") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "")),
              detail: snippet,
              data: %{cause: "xcodebuild", label: label}
            }

          nil ->
            cond do
              xcode_missing?(down) ->
                %{
                  summary:
                    ios_summary(
                      stage,
                      context,
                      "Xcode command-line tools are missing or unavailable"
                    ),
                  remediation: [
                    "Install Xcode / command-line tools (`xcode-select --install`).",
                    "Run `mix dala.doctor --section Tools` to verify xcodebuild/xcrun."
                  ],
                  detail: nil,
                  data: %{cause: "xcode_missing"}
                }

              signing_problem?(down) ->
                %{
                  summary: ios_summary(stage, context, "iOS signing/provisioning failed"),
                  remediation: [
                    "Check `ios_team_id`, `ios_sign_identity`, and `ios_profile_uuid` in dala.exs.",
                    "Run `mix dala.doctor --section Build` and verify the profile is installed.",
                    rerun_command(result, context)
                  ],
                  detail: nil,
                  data: %{cause: "signing"}
                }

              true ->
                generic("ios", stage, result, context)
            end
        end
    end
  end

  defp missing_tool(platform, _stage, result, context) do
    cmd = result.command || "command"

    {summary, remediation} =
      case {platform, cmd} do
        {"android", "adb"} ->
          {"`adb` was not found on PATH",
           [
             "Install Android platform-tools and ensure `adb` is on PATH.",
             "Run `mix dala.doctor --section Tools`."
           ]}

        {"android", "bash"} ->
          {"`bash` was not found while running the Android build",
           ["Install bash and retry the build.", rerun_command(result, context)]}

        {"ios", "bash"} ->
          {"`bash` was not found while running the iOS build",
           ["Install bash and retry the build.", rerun_command(result, context)]}

        {"ios", "xcrun"} ->
          {"`xcrun` was not found",
           [
             "Install Xcode command-line tools (`xcode-select --install`).",
             "Run `mix dala.doctor --section Tools`."
           ]}

        _ ->
          {"Required command `#{cmd}` was not found",
           ["Install `#{cmd}` and ensure it is on PATH.", rerun_command(result, context)]}
      end

    %{
      summary: summary,
      remediation: remediation,
      detail: nil,
      data: %{cause: "missing_executable", command: cmd}
    }
  end

  defp sdk_problem?(down, output) do
    String.contains?(down, "sdk location not found") or
      (String.contains?(down, "android sdk") and String.contains?(down, "not found")) or
      String.contains?(down, "sdk.dir") or
      String.contains?(down, "local.properties") or
      String.contains?(output, "ANDROID_HOME") or
      String.contains?(down, "failed to find target") or
      (String.contains?(down, "license") and String.contains?(down, "android"))
  end

  defp sdk_remediation(output) do
    down = String.downcase(output || "")

    base = [
      "Set `ANDROID_HOME`/`ANDROID_SDK_ROOT` or create `android/local.properties` with `sdk.dir=...`.",
      "Run `mix dala.install` to generate Android project config, or `mix dala.doctor --section Tools` to diagnose."
    ]

    cond do
      String.contains?(down, "local.properties") ->
        [
          "Create/fix `android/local.properties` (for example `sdk.dir=/path/to/Android/sdk`)."
          | base
        ]

      String.contains?(down, "android_home") or String.contains?(output, "ANDROID_HOME") ->
        ["Export ANDROID_HOME to your Android SDK path." | base]

      true ->
        base
    end
  end

  defp java_problem?(down) do
    String.contains?(down, "unsupported class file major version") or
      String.contains?(down, "could not determine java version") or
      String.contains?(down, "no java runtime") or
      String.contains?(down, "requires java") or
      java_home_problem?(down)
  end

  defp java_home_problem?(down) do
    String.contains?(down, "error: java_home") or
      String.contains?(down, "invalid java home") or
      (String.contains?(down, "java_home") and
         (String.contains?(down, "not set") or String.contains?(down, "does not point")))
  end

  defp rust_android_problem?(down, output) do
    String.contains?(down, "libdala_beam.a") or
      String.contains?(down, "libdala_nif.a") or
      (String.contains?(down, "failed to build dala_") and String.contains?(down, "android")) or
      (String.contains?(down, "rustup target add") and String.contains?(down, "android")) or
      (String.contains?(output, "Dala Android build:") and
         (String.contains?(down, "cargo") or String.contains?(down, "ndk linker")))
  end

  defp rust_android_summary(down, _output) do
    cond do
      String.contains?(down, "libdala_beam.a") and String.contains?(down, "missing") ->
        "Rust Android native library libdala_beam.a is missing"

      String.contains?(down, "libdala_nif.a") and String.contains?(down, "missing") ->
        "Rust Android native library libdala_nif.a is missing"

      String.contains?(down, "ndk linker not found") ->
        "Android NDK linker/toolchain is missing"

      String.contains?(down, "cargo not found") ->
        "Rust cargo toolchain is missing"

      String.contains?(down, "failed to build dala_beam") ->
        "Rust build failed for dala_beam (Android)"

      String.contains?(down, "failed to build dala_nif") ->
        "Rust build failed for dala_nif (Android)"

      true ->
        "Rust Android cross-compilation failed"
    end
  end

  defp rust_android_remediation(down, _output, result, context) do
    manual_build =
      cond do
        String.contains?(down, "libdala_nif.a") ->
          "Build the missing Dala NIF library from your Dala source: `cd <dala_dir> && CARGO_TARGET_DIR=target cargo build --manifest-path native/dala_nif/Cargo.toml --target aarch64-linux-android --release --lib` (or rerun `mix dala.deploy --native --android` / `mix dala.prebuild --android` to auto-build missing libraries before Gradle)."

        String.contains?(down, "libdala_beam.a") ->
          "Build the Dala Android Rust libraries from your Dala source: `cd <dala_dir> && CARGO_TARGET_DIR=target cargo build --manifest-path android/jni/rust/Cargo.toml --target aarch64-linux-android --release` (or rerun `mix dala.deploy --native --android` / `mix dala.prebuild --android` to auto-build missing libraries before Gradle)."

        true ->
          "Build the Dala Android Rust libraries from your Dala source (or rerun `mix dala.deploy --native --android` / `mix dala.prebuild --android` to auto-build missing libraries before Gradle)."
      end

    base = [
      manual_build,
      "Install Rust targets: `rustup target add aarch64-linux-android armv7-linux-androideabi`.",
      "Ensure Android NDK is installed and visible to Gradle/CMake (ANDROID_NDK_HOME or SDK Manager).",
      "Ensure cargo is on PATH (install via https://rustup.rs).",
      rerun_command(result, context)
    ]

    cond do
      String.contains?(down, "rustup target add") ->
        [extract_rustup_hint(down) | base]

      String.contains?(down, "ndk linker not found") ->
        [
          "Install Android NDK via Android SDK Manager and rerun (CMake could not find the NDK clang linker)."
          | base
        ]

      String.contains?(down, "cargo not found") ->
        ["Install Rust (https://rustup.rs) and ensure `cargo` is on PATH." | base]

      true ->
        base
    end
    |> Enum.uniq()
  end

  defp rust_android_detail(output) do
    output
    |> String.split("\n")
    |> Enum.find(fn line ->
      down = String.downcase(line || "")

      String.contains?(down, "libdala_beam.a") or String.contains?(down, "libdala_nif.a") or
        String.contains?(down, "failed to build dala_") or
        String.contains?(down, "rustup target add") or
        String.contains?(down, "ndk linker not found")
    end)
    |> case do
      nil -> nil
      line -> String.trim(line)
    end
  end

  defp extract_rustup_hint(down) do
    down
    |> String.split("\n")
    |> Enum.find(&String.contains?(&1, "rustup target add"))
    |> case do
      nil -> "Install the missing Rust Android target with `rustup target add <target>`. "
      line -> "Install the missing Rust Android target: `#{String.trim(line)}`"
    end
  end

  defp resource_linking_problem?(down) do
    String.contains?(down, "android resource linking failed") or
      String.contains?(down, "aapt: error")
  end

  defp resource_linking_classification(stage, result, context, output) do
    resource = extract_missing_resource(output)

    summary =
      if resource do
        android_summary(stage, context, "Missing Android resource #{resource}")
      else
        android_summary(stage, context, "Android resource linking failed")
      end

    %{
      summary: summary,
      remediation: resource_linking_remediation(resource, result, context),
      detail: resource_linking_detail(output),
      data: %{cause: "resource_linking", resource: resource}
    }
  end

  defp resource_linking_remediation(resource, result, context) do
    base =
      cond do
        is_nil(resource) ->
          [
            "Inspect the Gradle log for the `Android resource linking failed` line to identify the missing resource.",
            "Add the missing resource under android/app/src/main/res/ or fix the reference."
          ]

        String.starts_with?(resource, "mipmap/ic_launcher") ->
          [
            "Generate launcher icons with `mix dala.icon` (custom icon) or `mix dala.install` (placeholder icons).",
            "Icon files are written under android/app/src/main/res/mipmap-*/."
          ]

        true ->
          [
            "Add the missing `#{resource}` resource under android/app/src/main/res/.",
            "Or fix the reference so it points to an existing resource."
          ]
      end

    base ++ [rerun_command(result, context)]
  end

  defp extract_missing_resource(output) do
    output
    |> String.split("\n")
    |> Enum.find_value(fn line ->
      case Regex.run(@resource_error_regex, line) do
        [_, resource] -> String.trim_trailing(resource, ".")
        _ -> nil
      end
    end)
  end

  defp resource_linking_detail(output) do
    lines = String.split(output || "", "\n")

    find_line(lines, fn down -> Regex.match?(@resource_error_regex, down) end) ||
      find_line(lines, &String.contains?(&1, "aapt: error")) ||
      find_line(lines, &String.contains?(&1, "android resource linking failed"))
  end

  defp find_line(lines, down_predicate) do
    case Enum.find(lines, &down_predicate.(String.downcase(&1 || ""))) do
      nil -> nil
      line -> String.trim(line)
    end
  end

  defp gradle_problem?(stage, down) do
    stage in [:gradle, :build_script] and
      (String.contains?(down, "gradle") or String.contains?(down, "build failed") or
         String.contains?(down, "execution failed") or String.contains?(down, "could not resolve"))
  end

  defp apk_install_problem?(stage, down, output) do
    stage in [:install] or String.contains?(down, "install_failed") or
      String.contains?(output, "INSTALL_FAILED")
  end

  defp apk_install_detail(output) do
    output
    |> String.split("\n")
    |> Enum.find(&String.contains?(&1 || "", "INSTALL_FAILED"))
    |> case do
      nil -> nil
      line -> String.trim(line)
    end
  end

  defp xcode_missing?(down) do
    String.contains?(down, "xcode-select") or
      String.contains?(down, "xcrun: error") or
      String.contains?(down, "unable to find utility")
  end

  defp signing_problem?(down) do
    String.contains?(down, "codesign") or
      String.contains?(down, "provisioning profile") or
      String.contains?(down, "no signing certificate") or
      String.contains?(down, "development team")
  end

  defp generic(platform, stage, result, context) do
    %{
      summary: generic_summary(platform, stage, context, result),
      remediation: [
        rerun_command(result, context),
        "Inspect the full log for the first error."
      ],
      detail: nil,
      data: %{cause: "unknown"}
    }
  end

  defp generic_summary(platform, stage, context, result) do
    label = context[:label] || context[:task] || stage_label(stage)
    exit = if is_integer(result.exit_code), do: " (exit #{result.exit_code})", else: ""

    "#{String.upcase(to_string(platform))} #{label} failed#{exit}"
  end

  defp android_summary(_stage, context, message) do
    prefix = context[:label] || context[:task] || "Android build"
    "#{prefix}: #{message}"
  end

  defp ios_summary(_stage, context, message) do
    prefix = context[:label] || "iOS build"
    "#{prefix}: #{message}"
  end

  defp rerun_command(result, context) do
    case context[:rerun] do
      cmd when is_binary(cmd) and cmd != "" -> "Rerun: #{cmd}"
      _ -> "Rerun: #{result.display}"
    end
  end

  defp stage_label(stage) when is_atom(stage),
    do: stage |> Atom.to_string() |> String.replace("_", " ")

  defp stage_label(stage), do: to_string(stage)
end
