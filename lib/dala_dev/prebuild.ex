defmodule DalaDev.Prebuild do
  @moduledoc """
  Canonical prebuild step for missing native build artifacts.

  This module detects supported native artifacts required by selected platforms
  and builds them when prerequisites are available. It is intentionally
  side-effectful only for artifact preparation (not device/deploy actions).
  """

  alias DalaDev.{Config, NativeBuild.AndroidRust}

  @type item :: %{
          platform: :android | :ios,
          kind: atom(),
          status: :ok | :built | :skipped | :error,
          message: String.t(),
          detail: String.t() | nil,
          remediation: [String.t()],
          path: String.t() | nil,
          issue: map() | nil
        }

  @type report :: %{
          ok: boolean(),
          status: :ok | :noop | :error,
          items: [item()],
          errors: [item()]
        }

  @spec run(keyword()) :: {:ok, report()} | {:error, report()}
  def run(opts \\ []) do
    project_dir = Keyword.get(opts, :project_dir, File.cwd!())
    platforms = Keyword.get(opts, :platforms, default_platforms(project_dir, opts))

    items =
      platforms
      |> Enum.flat_map(&prebuild_platform(&1, project_dir, opts))

    errors = Enum.filter(items, &(&1.status == :error))

    status =
      cond do
        errors != [] -> :error
        Enum.any?(items, &(&1.status == :built)) -> :ok
        true -> :noop
      end

    report = %{ok: errors == [], status: status, items: items, errors: errors}
    if report.ok, do: {:ok, report}, else: {:error, report}
  end

  @spec default_platforms(String.t(), keyword()) :: [:android | :ios]
  def default_platforms(project_dir, opts \\ []) do
    cond do
      is_list(opts[:platforms]) and opts[:platforms] != [] ->
        opts[:platforms]

      true ->
        []
        |> maybe_add(:android, has_android_project?(project_dir))
        |> maybe_add(:ios, has_ios_project?(project_dir))
        |> case do
          [] -> [:android]
          platforms -> platforms
        end
    end
  end

  @doc """
  Returns true when an error item is caused by missing prerequisites/source/config
  rather than an actual build attempt failure.
  """
  @spec prerequisite_issue?(item() | map() | atom() | nil) :: boolean()
  def prerequisite_issue?(%{issue: issue}), do: prerequisite_issue?(issue)
  def prerequisite_issue?(%{kind: kind}), do: prerequisite_issue?(kind)

  def prerequisite_issue?(kind)
      when kind in [
             :missing_dala_dir,
             :missing_source,
             :unsupported_abi,
             :missing_cargo,
             :missing_ndk,
             :missing_ndk_linker,
             :missing_rust_target
           ],
      do: true

  def prerequisite_issue?(_), do: false

  defp prebuild_platform(:android, project_dir, opts) do
    if has_android_project?(project_dir) or Keyword.get(opts, :force, false) do
      case resolve_android_prebuild_opts(opts) do
        {:ok, android_opts} ->
          [
            prebuild_android_rust(project_dir, android_opts, :beam),
            prebuild_android_rust(project_dir, android_opts, :nif)
          ]

        {:error, reason} ->
          [
            error_item(:android, :android_rust, %{
              kind: :invalid_target,
              message: reason,
              remediation: [
                "Pass a valid --target (#{Enum.join(DalaDev.Build.Targets.native_envs(), ", ")}) or a supported --abis value."
              ]
            })
          ]
      end
    else
      [
        %{
          platform: :android,
          kind: :android_rust,
          status: :skipped,
          message: "Android prebuild skipped (no android/ project found)",
          detail: nil,
          remediation: [],
          path: nil,
          issue: nil
        }
      ]
    end
  end

  defp prebuild_platform(:ios, _project_dir, _opts) do
    [
      %{
        platform: :ios,
        kind: :none,
        status: :skipped,
        message: "No iOS native artifact prebuild providers are configured",
        detail: nil,
        remediation: [],
        path: nil,
        issue: nil
      }
    ]
  end

  defp prebuild_platform(_other, _project_dir, _opts), do: []

  defp resolve_android_prebuild_opts(opts) do
    explicit_abis = Keyword.get(opts, :android_abis)
    target = Keyword.get(opts, :target)

    cond do
      is_list(explicit_abis) and explicit_abis != [] ->
        {:ok, Keyword.put_new(opts, :android_abis, explicit_abis)}

      is_binary(target) and target != "" ->
        with {:ok, env} <-
               DalaDev.Build.Targets.resolve_native_env(
                 platform: :android,
                 target: target,
                 device: Keyword.get(opts, :device),
                 android_devices: Keyword.get(opts, :android_devices, []),
                 host_arch: Keyword.get(opts, :host_arch, DalaDev.Build.Targets.host_arch())
               ) do
          {:ok, Keyword.put(opts, :android_abis, env.abis)}
        end

      true ->
        {:ok, Keyword.put_new(opts, :android_abis, AndroidRust.required_abis())}
    end
  end

  defp prebuild_android_rust(project_dir, opts, artifact) do
    dala_dir = Keyword.get(opts, :dala_dir) || load_dala_dir(project_dir)
    abis = Keyword.get(opts, :android_abis, AndroidRust.required_abis())
    missing_before = AndroidRust.missing_libraries(dala_dir || "", abis, artifact)

    ensure_fun =
      Keyword.get(opts, :android_ensure, fn dir, ensure_opts ->
        AndroidRust.ensure(dir, ensure_opts)
      end)

    rust_opts =
      opts
      |> Keyword.put_new(:project_dir, project_dir)
      |> Keyword.put(:abis, abis)
      |> Keyword.put(:artifact, artifact)

    case ensure_fun.(dala_dir, rust_opts) do
      :ok ->
        if missing_before == [] do
          ok_item(
            :android,
            kind_for_artifact(artifact),
            "Android Rust #{artifact} libraries are up to date",
            detail: present_detail(dala_dir, abis, artifact)
          )
        else
          built_item(
            :android,
            kind_for_artifact(artifact),
            "Built missing Android Rust #{artifact} libraries",
            detail: built_detail(missing_before)
          )
        end

      {:error, issue} ->
        error_item(:android, kind_for_artifact(artifact), issue)
    end
  rescue
    e ->
      error_item(:android, kind_for_artifact(artifact), %{
        kind: :exception,
        message: "Android Rust prebuild crashed: #{Exception.message(e)}",
        remediation: ["Run `mix dala.prebuild --android` to retry."]
      })
  end

  defp kind_for_artifact(:beam), do: :android_rust_beam
  defp kind_for_artifact(:nif), do: :android_rust_nif

  defp load_dala_dir(project_dir) do
    project_dir
    |> Config.load_dala_config_from()
    |> Keyword.get(:dala_dir)
  end

  defp present_detail(dala_dir, abis, artifact) when is_binary(dala_dir) do
    dala_dir
    |> AndroidRust.library_status(abis, artifact)
    |> Enum.filter(& &1.present?)
    |> Enum.map(fn item -> "#{item.abi}: #{item.path}" end)
    |> Enum.join("\n")
  end

  defp present_detail(_, _, _), do: nil

  defp built_detail(items) do
    items
    |> Enum.map(fn item -> "#{item.abi} (#{item.target})" end)
    |> Enum.join(", ")
  end

  defp ok_item(platform, kind, message, opts) do
    %{
      platform: platform,
      kind: kind,
      status: :ok,
      message: message,
      detail: Keyword.get(opts, :detail),
      remediation: [],
      path: nil,
      issue: nil
    }
  end

  defp built_item(platform, kind, message, opts) do
    %{
      platform: platform,
      kind: kind,
      status: :built,
      message: message,
      detail: Keyword.get(opts, :detail),
      remediation: [],
      path: nil,
      issue: nil
    }
  end

  defp error_item(platform, kind, issue) do
    %{
      platform: platform,
      kind: kind,
      status: :error,
      message: issue[:message] || "Native prebuild failed",
      detail: issue[:detail] || issue[:path],
      remediation: issue[:remediation] || ["Run `mix dala.prebuild --android`."],
      path: issue[:path],
      issue: issue
    }
  end

  defp has_android_project?(project_dir), do: File.dir?(Path.join(project_dir, "android"))
  defp has_ios_project?(project_dir), do: File.exists?(Path.join(project_dir, "ios/build.sh"))

  defp maybe_add(list, _item, false), do: list
  defp maybe_add(list, item, true), do: list ++ [item]
end
