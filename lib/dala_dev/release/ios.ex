defmodule DalaDev.Release.Ios do
  @moduledoc false

  @doc """
  Build a signed `.ipa` for App Store / TestFlight distribution.

  Returns `{:ok, ipa_path}` or `{:error, reason}`.
  """
  @spec build_ipa(keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def build_ipa(opts \\ []) do
    load_config = Keyword.get(opts, :load_config, fn -> DalaDev.NativeBuild.__load_config__() end)
    check_macos = Keyword.get(opts, :check_macos, &check_macos/0)
    check_xcrun = Keyword.get(opts, :check_xcrun, &check_xcrun/0)

    resolve_signing =
      Keyword.get(opts, :resolve_signing, &DalaDev.Release.Signing.resolve_distribution_signing/1)

    ensure_otp = Keyword.get(opts, :ensure_otp, &DalaDev.OtpDownloader.ensure_ios_device/0)
    exec = Keyword.get(opts, :exec, &System.cmd/3)
    output_dir = Keyword.get(opts, :output_dir, Path.expand("_build/dala_release"))
    script_path = Keyword.get(opts, :script_path, "ios/release_device.sh")

    cfg = load_config.()

    with :ok <- check_macos.(),
         :ok <- check_xcrun.(),
         {:ok, cfg} <- resolve_signing.(cfg),
         {:ok, otp_root} <- ensure_otp.() do
      File.mkdir_p!(Path.dirname(script_path))
      File.write!(script_path, release_device_sh())
      File.chmod!(script_path, 0o755)

      env = release_env(cfg, otp_root)
      File.mkdir_p!(output_dir)

      env = [{"DALA_RELEASE_OUTPUT_DIR", output_dir} | env]

      case exec.("bash", [script_path], env: env, stderr_to_stdout: true, into: IO.stream()) do
        {_, 0} ->
          app_name = Mix.Project.config()[:app] |> to_string() |> Macro.camelize()
          ipa_path = Path.join(output_dir, "#{app_name}.ipa")
          {:ok, ipa_path}

        {_, _} ->
          {:error, "release_device.sh failed — check output above"}
      end
    end
  end

  defp release_env(cfg, otp_root) do
    app_atom = Mix.Project.config()[:app]
    app_name = app_atom |> to_string() |> Macro.camelize()
    app_module = to_string(app_atom)
    elixir_lib = DalaDev.NativeBuild.__resolve_elixir_lib__(cfg[:elixir_lib])
    epmd_src = cfg[:ios_epmd_build_src] || otp_root

    [
      {"DALA_DIR", Path.expand(cfg[:dala_dir])},
      {"DALA_ELIXIR_LIB", Path.expand(elixir_lib)},
      {"DALA_IOS_DEVICE_OTP_ROOT", otp_root},
      {"DALA_IOS_EPMD_BUILD_SRC", epmd_src},
      {"DALA_IOS_BUNDLE_ID", cfg[:bundle_id]},
      {"DALA_IOS_TEAM_ID", cfg[:ios_team_id]},
      {"DALA_IOS_SIGN_IDENTITY", cfg[:ios_dist_sign_identity]},
      {"DALA_IOS_PROFILE_UUID", cfg[:ios_dist_profile_uuid]},
      {"DALA_APP_NAME", app_name},
      {"DALA_APP_MODULE", app_module}
    ]
  end

  defp check_macos do
    case :os.type() do
      {:unix, :darwin} -> :ok
      _ -> {:error, "mix dala.release is only supported on macOS (Xcode is required)."}
    end
  end

  defp check_xcrun do
    if System.find_executable("xcrun") do
      :ok
    else
      {:error, "xcrun not found on PATH — install Xcode and run `xcode-select --install`."}
    end
  end

  defp release_device_sh, do: DalaDev.Release.Script.release_device_sh()
end
