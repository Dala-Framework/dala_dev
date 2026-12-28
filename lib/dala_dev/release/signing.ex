defmodule DalaDev.Release.Signing do
  @moduledoc false

  @identity_line_pattern DalaDev.Utils.compile_regex("\\d+\\) [0-9A-F]+ \"([^\"]+)\"")

  @plist_uuid_pattern DalaDev.Utils.compile_regex("<key>UUID</key>\\s*<string>([^<]+)</string>")

  @plist_app_id_pattern DalaDev.Utils.compile_regex(
                          "<key>application-identifier</key>\\s*<string>([^<]+)</string>"
                        )

  @plist_team_id_pattern DalaDev.Utils.compile_regex(
                           "<key>TeamIdentifier</key>\\s*<array>\\s*<string>([^<]+)</string>"
                         )

  @spec resolve_distribution_signing(keyword()) :: {:ok, keyword()} | {:error, String.t()}
  def resolve_distribution_signing(cfg) do
    bundle_id = cfg[:bundle_id]

    with {:ok, identity} <- resolve_dist_identity(cfg[:ios_dist_sign_identity]),
         {:ok, {profile_uuid, team_id}} <-
           resolve_dist_profile(cfg[:ios_dist_profile_uuid], bundle_id, cfg[:ios_team_id]) do
      {:ok,
       cfg
       |> Keyword.put(:ios_dist_sign_identity, identity)
       |> Keyword.put(:ios_dist_profile_uuid, profile_uuid)
       |> Keyword.put(:ios_team_id, team_id)}
    end
  end

  defp resolve_dist_identity(identity) when is_binary(identity), do: {:ok, identity}

  defp resolve_dist_identity(_) do
    case sys_cmd("security", ["find-identity", "-v", "-p", "codesigning"],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        identities =
          Regex.scan(@identity_line_pattern, output)
          |> Enum.map(fn [_, full] -> full end)
          |> Enum.filter(&String.contains?(&1, "Apple Distribution"))
          |> Enum.uniq()

        case identities do
          [] ->
            {:error,
             """
             No Apple Distribution signing certificate found in the keychain.

             You need a paid Apple Developer Program account ($99/year) to get
             a Distribution certificate. Once enrolled:
               1. Open Xcode → Settings → Accounts → your Apple ID
               2. Click "Manage Certificates" → "+" → "Apple Distribution"
               3. Close Xcode

             Then re-run `mix dala.release`.

             (For development-only builds to your own device, use
             `mix dala.deploy --native` — that uses an Apple Development cert.)
             """}

          [identity] ->
            DalaDev.Output.info("  Auto-detected distribution identity: #{identity}")
            {:ok, identity}

          many ->
            choices = Enum.map_join(many, "\n", &"    #{&1}")

            {:error,
             """
             Multiple distribution identities found — set ios_dist_sign_identity
             in dala.exs:

                 config :dala_dev,
                   ios_dist_sign_identity: "Apple Distribution: You (ABC123XYZ4)"

             Available:
             #{choices}
             """}
        end

      {out, _} ->
        {:error, "security find-identity failed: #{out}"}
    end
  end

  defp sys_cmd(cmd, args, opts) do
    runner = Process.get(:dala_signing_sys_cmd, &System.cmd/3)
    runner.(cmd, args, opts)
  end

  defp profile_dirs do
    Process.get(:dala_signing_profile_dirs, fn ->
      [
        Path.expand("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
        Path.expand("~/Library/MobileDevice/Provisioning Profiles")
      ]
    end).()
  end

  defp resolve_dist_profile(uuid, _bundle_id, team_id)
       when is_binary(uuid) and is_binary(team_id),
       do: {:ok, {uuid, team_id}}

  defp resolve_dist_profile(uuid, bundle_id, _team_id) do
    dirs = profile_dirs()

    all_profiles =
      Enum.flat_map(dirs, &Path.wildcard(Path.join(&1, "*.mobileprovision")))
      |> Enum.flat_map(&parse_mobileprovision/1)

    app_store_profiles =
      Enum.filter(all_profiles, fn %{
                                     provisioned_devices?: pd,
                                     provisions_all_devices?: pad
                                   } ->
        not pd and not pad
      end)

    matches =
      Enum.filter(app_store_profiles, fn %{app_id: aid} ->
        String.ends_with?(aid, ".#{bundle_id}") or String.ends_with?(aid, ".*")
      end)

    candidates =
      if is_binary(uuid) do
        Enum.filter(matches, &(&1.uuid == uuid))
      else
        exact = Enum.filter(matches, &String.ends_with?(&1.app_id, ".#{bundle_id}"))
        if exact != [], do: exact, else: matches
      end

    case candidates do
      [] ->
        {:error,
         """
         No App Store provisioning profile found for bundle ID '#{bundle_id}'.

         To create one:
           1. Enroll in the Apple Developer Program (paid, $99/yr)
           2. Run: mix dala.provision --distribution

         Or in Xcode: Settings → Accounts → Download Manual Profiles after
         registering an App Store distribution profile in App Store Connect.
         """}

      [%{uuid: u, team_id: t, app_id: aid}] ->
        unless is_binary(uuid) do
          DalaDev.Output.info("  Auto-detected App Store profile: #{u} (team #{t})")

          if String.ends_with?(aid, ".*") do
            DalaDev.Output.warn(
              "    using wildcard profile — run `mix dala.provision --distribution` to create a dedicated one for #{bundle_id}"
            )
          end
        end

        {:ok, {u, t}}

      many ->
        choices = Enum.map_join(many, "\n", fn %{uuid: u, app_id: a} -> "    #{u}  (#{a})" end)

        {:error,
         """
         Multiple App Store profiles match '#{bundle_id}' — set
         ios_dist_profile_uuid in dala.exs:

             config :dala_dev,
               ios_dist_profile_uuid: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

         Matching profiles:
         #{choices}
         """}
    end
  end

  @spec parse_mobileprovision(String.t()) :: [map()]
  def parse_mobileprovision(path) do
    with {:ok, data} <- File.read(path),
         {s, _} <- :binary.match(data, "<?xml"),
         {e, len} <- :binary.match(data, "</plist>") do
      xml = binary_part(data, s, e - s + len)
      uuid = capture(xml, @plist_uuid_pattern)
      app_id = capture(xml, @plist_app_id_pattern)
      team = capture(xml, @plist_team_id_pattern)

      pd = String.contains?(xml, "<key>ProvisionedDevices</key>")
      pad = String.contains?(xml, "<key>ProvisionsAllDevices</key>")

      case {uuid, app_id, team} do
        {u, a, t} when is_binary(u) and is_binary(a) and is_binary(t) ->
          [
            %{
              uuid: u,
              app_id: a,
              team_id: t,
              provisioned_devices?: pd,
              provisions_all_devices?: pad
            }
          ]

        _ ->
          []
      end
    else
      _ -> []
    end
  end

  defp capture(xml, regex) do
    case Regex.run(regex, xml) do
      [_, val] -> String.trim(val)
      _ -> nil
    end
  end
end
