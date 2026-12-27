defmodule DalaDev.Release do
  @moduledoc """
  Build a signed, App-Store-ready iOS `.ipa` for the current Dala project.

  Mirrors `DalaDev.NativeBuild`'s physical-device build pipeline but signs
  with a distribution identity, embeds an App Store provisioning profile,
  drops EPMD + the distribution-related BEAM args (the `DALA_RELEASE` flag),
  and packages the `.app` as a `.ipa` instead of installing it.

  Output path: `_build/dala_release/<App>.ipa`.

  ## Required dala.exs keys

      config :dala_dev,
        bundle_id:                "com.example.app",
        ios_team_id:              "ABC123XYZ4",
        # Distribution-only — falls back to auto-detect if absent:
        ios_dist_sign_identity:   "Apple Distribution: Your Name (ABC123XYZ4)",
        ios_dist_profile_uuid:    "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

  Auto-detection looks for `Apple Distribution: ...` certificates in the
  keychain and picks the first matching App Store provisioning profile
  (one with no `ProvisionedDevices` and no `ProvisionsAllDevices`).
  """

  @doc """
  Build a signed `.ipa` for App Store / TestFlight distribution.

  Returns `{:ok, ipa_path}` or `{:error, reason}`.
  """
  @spec build_ipa(keyword()) :: {:ok, String.t()} | {:error, String.t()}
  defdelegate build_ipa(opts \\ []), to: DalaDev.Release.Ios

  # ── Signing config ───────────────────────────────────────────────────────────

  @doc false
  @spec resolve_distribution_signing(keyword()) :: {:ok, keyword()} | {:error, String.t()}
  defdelegate resolve_distribution_signing(cfg), to: DalaDev.Release.Signing

  @doc false
  @spec parse_mobileprovision(String.t()) :: [map()]
  defdelegate parse_mobileprovision(path), to: DalaDev.Release.Signing
end
