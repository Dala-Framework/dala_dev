defmodule DalaDev.NativeBuild do
  @moduledoc """
  Builds native binaries (APK for Android, .app bundle for iOS simulator)
  for the current Dala project.

  Reads paths from `dala.exs` in the project root. If `dala.exs` is missing
  or paths haven't been configured, prints instructions and exits.

  OTP runtimes for Android and iOS are downloaded automatically from GitHub
  and cached at `~/.dala/cache/` by `DalaDev.OtpDownloader`.

  ## dala.exs keys

    * `:dala_dir`           — dala library repo (native C/ObjC/Swift source)
    * `:elixir_lib`        — Elixir stdlib lib dir
  """

  @doc """
  Builds native binaries for all platforms present in the project.
  Runs Android Gradle build if `android/` dir exists.
  Runs iOS build script if `ios/build.sh` exists (simulator), or
  `xcodebuild` if targeting a physical iOS device via `device:` opt.
  """
  @spec build_all(keyword()) :: [:ok | {:error, term()}]
  def build_all(opts \\ []) do
    cfg = DalaDev.Build.Config.load_config(File.cwd!())
    platforms = Keyword.get(opts, :platforms, [:android, :ios])
    device_id = Keyword.get(opts, :device, nil)
    release = Keyword.get(opts, :release, false)
    platforms = narrow_platforms_for_device(platforms, device_id)

    results = []

    # Skip Android when its toolchain isn't installed instead of failing the
    # build half an hour into a partial-setup user's first deploy. Default
    # `mix dala.deploy` (no platform flag) targets every platform with a
    # `<dir>/` scaffold, but users who only set up iOS hit a Gradle error
    # half a build later — annoying, and fixable by checking up front.
    results =
      cond do
        :android not in platforms ->
          results

        not File.dir?("android") ->
          results

        not android_toolchain_available?() ->
          warn_skipped_android()
          results

        release ->
          [build_android_release(cfg) | results]

        true ->
          [build_android(cfg, device_id) | results]
      end

    results =
      if :ios in platforms do
        physical_udid =
          cond do
            is_binary(device_id) and DalaDev.Build.Targets.ios_physical_udid?(device_id) ->
              device_id

            is_nil(device_id) ->
              DalaDev.Build.Targets.detect_physical_ios()

            true ->
              nil
          end

        # --all fans out to every available iOS target instead of letting the
        # physical-device branch win silently (docs/reference/issues.md #5).
        targets =
          ios_build_targets(%{
            toolchain: ios_toolchain_available?(),
            sim_script: File.exists?("ios/build.sh"),
            physical_udid: physical_udid,
            all_devices: Keyword.get(opts, :all_devices, false)
          })

        if targets == [] and not ios_toolchain_available?() do
          warn_skipped_ios()
        end

        Enum.reduce(targets, results, fn
          :physical, acc -> [build_ios_physical(cfg, physical_udid) | acc]
          :sim, acc -> [build_ios(cfg) | acc]
        end)
      else
        results
      end

    if results == [] do
      DalaDev.Output.warn(
        "  No native build targets found (missing android/ or ios/build.sh, or toolchains)"
      )
    end

    Enum.each(results, fn
      {:ok, platform} ->
        DalaDev.Output.success("  ✓ #{platform} native build complete")

      {:error, platform, reason} ->
        DalaDev.Output.error("  ✗ #{platform} native build failed: #{reason}")
    end)

    ok_count = Enum.count(results, &match?({:ok, _}, &1))
    ok_count == length(results)
  end

  # ── Android ──────────────────────────────────────────────────────────────────

  defp build_android(cfg, device_id) do
    DalaDev.Output.info("  Building Android APK (debug)...")
    bundle_id = cfg[:bundle_id] || DalaDev.Config.bundle_id()
    apk = "android/app/build/outputs/apk/debug/app-debug.apk"

    with {:ok, otp_arm64} <- DalaDev.OtpDownloader.ensure_android("arm64-v8a"),
         {:ok, otp_arm32} <- DalaDev.OtpDownloader.ensure_android("armeabi-v7a"),
         :ok <- ensure_jni_libs(otp_arm64, "arm64-v8a"),
         :ok <- ensure_jni_libs(otp_arm32, "armeabi-v7a"),
         :ok <- gradle_assemble(),
         :ok <- adb_install_all(apk, bundle_id, device_id),
         :ok <-
           push_otp_release_android(
             bundle_id,
             cfg[:elixir_lib],
             otp_arm64,
             otp_arm32,
             device_id
           ) do
      {:ok, "Android"}
    else
      {:error, reason} -> {:error, "Android", reason}
    end
  end

  defp build_android_release(cfg) do
    DalaDev.Output.info("  Building Android App Bundle (release)...")
    _bundle_id = cfg[:bundle_id] || DalaDev.Config.bundle_id()
    aab = "android/app/build/outputs/bundle/release/app-release.aab"

    with {:ok, otp_arm64} <- DalaDev.OtpDownloader.ensure_android("arm64-v8a"),
         {:ok, otp_arm32} <- DalaDev.OtpDownloader.ensure_android("armeabi-v7a"),
         :ok <- ensure_jni_libs(otp_arm64, "arm64-v8a"),
         :ok <- ensure_jni_libs(otp_arm32, "armeabi-v7a"),
         :ok <- gradle_bundle_release() do
      if File.exists?(aab) do
        size = File.stat!(aab).size
        DalaDev.Output.info("  AAB: #{aab}")
        DalaDev.Output.info("  Size: #{format_size(size)}")
        {:ok, "Android (release)"}
      else
        {:error, "AAB not found at #{aab}. Build may have failed."}
      end
    else
      {:error, "Android", reason} -> {:error, "Android (release)", reason}
    end
  end

  defp format_size(bytes) when bytes >= 1024 * 1024 do
    :io_lib.format("~.1fM", [bytes / (1024 * 1024)]) |> List.flatten() |> to_string()
  end

  defp format_size(bytes) when bytes >= 1024 do
    :io_lib.format("~.1fK", [bytes / 1024]) |> List.flatten() |> to_string()
  end

  defp format_size(bytes), do: "#{bytes}B"

  # Copies ERTS helper executables into jniLibs as lib*.so so Android grants
  # them the apk_data_file SELinux label (required for execve).
  defp ensure_jni_libs(otp_dir, abi) do
    jni_libs = "android/app/src/main/jniLibs/#{abi}"
    File.mkdir_p!(jni_libs)

    erts_bins = Path.wildcard("#{otp_dir}/erts-*/bin") |> List.first()

    if erts_bins do
      for {exe, lib} <- [
            {"erl_child_setup", "liberl_child_setup.so"},
            {"inet_gethost", "libinet_gethost.so"},
            {"epmd", "libepmd.so"}
          ] do
        src = Path.join(erts_bins, exe)
        dst = Path.join(jni_libs, lib)
        if File.exists?(src), do: cp(src, dst)
      end
    end

    :ok
  end

  defp gradle_assemble do
    gradle_build(:debug)
  end

  defp gradle_bundle_release do
    gradle_build(:release)
  end

  defp gradle_build(:debug) do
    DalaDev.Output.info("  Running Gradle assembleDebug...")
    DalaDev.Output.info("  (first build may take a few minutes while CMake compiles native code)")
    run_gradle("assembleDebug")
  end

  defp gradle_build(:release) do
    DalaDev.Output.info("  Running Gradle bundleRelease...")
    DalaDev.Output.info("  (first build may take a few minutes while CMake compiles native code)")
    apply_release_signing_config()
    run_gradle("bundleRelease")
  end

  defp run_gradle(task) do
    android_dir = Path.join(File.cwd!(), "android")
    gradlew = Path.join(android_dir, "gradlew")

    # Stale Gradle daemon registry locks accumulate when builds are killed (Ctrl+C,
    # force-stop, etc.) and cause subsequent runs to hang silently while the wrapper
    # waits to acquire the lock. Clear them before every build.
    clear_stale_gradle_locks()

    if File.exists?(gradlew) do
      # Run gradlew as `bash scriptpath args` rather than exec-ing it directly
      # or using `bash -c "cmd"`.
      #
      # When System.cmd exec's gradlew directly, Gradle's worker subprocesses
      # may inherit the Erlang port's I/O pipes. If they outlive the main JVM,
      # the pipe stays open and System.cmd never receives EOF — hanging forever.
      #
      # `bash scriptpath args` keeps bash as the parent process. bash exits when
      # the script finishes (even if exec'd children remain), cleanly closing the
      # pipe to Erlang.
      #
      # NOTE: Kotlin errors appear before "* What went wrong:" in the output.
      # If the build fails, scroll up or run `cd android && ./gradlew assembleDebug`.
      case System.cmd("bash", [gradlew, task, "--no-daemon"],
             cd: android_dir,
             stderr_to_stdout: true,
             into: IO.stream()
           ) do
        {_, 0} ->
          :ok

        {_, _} ->
          {:error,
           "Gradle failed — scroll up for errors\n  (or run: cd android && ./gradlew #{task})"}
      end
    else
      {:error, "gradlew not found at #{gradlew}"}
    end
  end

  defp apply_release_signing_config do
    cfg = DalaDev.Build.Config.load_config(File.cwd!())
    signing = cfg[:android_signing]

    if signing do
      store_file = signing[:store_file] |> Path.expand()
      store_password = signing[:store_password]
      key_alias = signing[:key_alias]
      key_password = signing[:key_password]

      unless File.exists?(store_file) do
        DalaDev.Output.warn("Warning: Keystore not found at #{store_file}")
      end

      # Write signing config to gradle.properties for the build
      props_path = Path.join("android", "gradle.properties")
      props = File.exists?(props_path) |> if(do: File.read!(props_path), else: "")

      signing_block = """
      # Android release signing (added by dala)
      android.injected.signing.store.file=#{store_file}
      android.injected.signing.store.password=#{store_password}
      android.injected.signing.key.alias=#{key_alias}
      android.injected.signing.key.password=#{key_password}
      """

      # Remove old signing config if present, then append new one
      props =
        props
        |> String.split("\n")
        |> Enum.reject(&String.contains?(&1, "android.injected.signing"))
        |> Enum.join("\n")

      File.write!(props_path, props <> signing_block)
    else
      DalaDev.Output.warn(
        "Warning: No android_signing config in dala.exs. Release build will use debug signing."
      )

      DalaDev.Output.info("  Add to dala.exs:")
      DalaDev.Output.info("")
      DalaDev.Output.info("    config :dala_dev,")
      DalaDev.Output.info("      android_signing: [")
      DalaDev.Output.info("        store_file: \"~/.android/keystore.jks\",")
      DalaDev.Output.info("        store_password: \"your_password\",")
      DalaDev.Output.info("        key_alias: \"your_alias\",")
      DalaDev.Output.info("        key_password: \"your_password\"")
      DalaDev.Output.info("      ]")
    end
  end

  # Remove stale Gradle lock files left behind when a build is interrupted
  # (Ctrl+C, kill, etc.). These cause the next run to hang indefinitely while
  # the wrapper waits to acquire the lock.
  defp clear_stale_gradle_locks do
    gradle_home =
      System.get_env("GRADLE_USER_HOME") ||
        Path.join(System.user_home!(), ".gradle")

    patterns = [
      "#{gradle_home}/daemon/*/registry.bin.lock",
      "#{gradle_home}/wrapper/dists/**/*.lck",
      "#{gradle_home}/native/**/*.lock",
      "#{gradle_home}/caches/**/*.lock",
      "#{gradle_home}/caches/**/*.lck"
    ]

    Enum.each(patterns, fn pattern ->
      Path.wildcard(pattern, match_dot: true) |> Enum.each(&File.rm/1)
    end)
  end

  defp adb_install_all(apk, bundle_id, device_id) do
    case System.cmd("adb", ["devices"], stderr_to_stdout: true) do
      {output, 0} ->
        serials =
          output
          |> String.split("\n")
          |> Enum.drop(1)
          |> Enum.filter(&String.contains?(&1, "\tdevice"))
          |> Enum.map(&hd(String.split(&1, "\t")))
          |> filter_serials(device_id)

        Enum.each(serials, fn serial ->
          DalaDev.Output.info("  Installing APK on #{serial}...")

          System.cmd("adb", ["-s", serial, "shell", "am", "force-stop", bundle_id],
            stderr_to_stdout: true
          )

          System.cmd("adb", ["-s", serial, "uninstall", bundle_id], stderr_to_stdout: true)

          {install_out, install_rc} =
            System.cmd("adb", ["-s", serial, "install", apk], stderr_to_stdout: true)

          if install_rc != 0 or String.contains?(install_out, "INSTALL_FAILED") do
            reason =
              install_out
              |> String.split("\n")
              |> Enum.find(&String.contains?(&1, "INSTALL_FAILED")) || String.trim(install_out)

            DalaDev.Output.warn("  ⚠  #{serial}: APK install failed — #{reason}")

            DalaDev.Output.info("     (OTP push will be skipped for this device)")
          else
            fix_erts_helper_labels(serial, bundle_id)
          end
        end)

        :ok

      {out, _} ->
        {:error, "adb devices failed: #{out}"}
    end
  end

  # Android 15 streaming install labels ERTS helper .so files as app_data_file
  # instead of apk_data_file, blocking execute_no_trans by untrusted_app.
  # Fix by chcon-ing them back to apk_data_file (requires root / emulator).
  defp fix_erts_helper_labels(serial, bundle_id) do
    adb = fn args -> System.cmd("adb", ["-s", serial | args], stderr_to_stdout: true) end

    # Only works on rooted/emulator builds — silently skip on real devices.
    rooted? =
      case adb.(["root"]) do
        {out, 0} -> out =~ "restarting" or out =~ "already running as root"
        _ -> false
      end

    if rooted? do
      :timer.sleep(800)

      {lib_dir_out, _} =
        adb.([
          "shell",
          "pm dump #{bundle_id} | grep nativeLibraryDir | head -1 | awk '{print $NF}'"
        ])

      lib_dir = String.trim(lib_dir_out)

      if lib_dir != "" do
        for lib <- ["liberl_child_setup.so", "libinet_gethost.so", "libepmd.so"] do
          adb.(["shell", "chcon", "u:object_r:apk_data_file:s0", "#{lib_dir}/#{lib}"])
        end
      end
    end
  end

  defp push_otp_release_android(bundle_id, elixir_lib, otp_arm64, otp_arm32, device_id) do
    app_data = "/data/data/#{bundle_id}/files"

    DalaDev.Output.info("  Pushing OTP release to device(s)...")

    case System.cmd("adb", ["devices"], stderr_to_stdout: true) do
      {output, 0} ->
        serials = parse_adb_serials(output) |> filter_serials(device_id)
        if serials == [], do: DalaDev.Output.info("  (no devices connected, skipping OTP push)")

        Enum.reduce_while(serials, :ok, fn serial, _ ->
          otp_dir = device_otp_dir(serial, otp_arm64, otp_arm32)

          result =
            try do
              push_otp_to_device(serial, bundle_id, app_data, otp_dir, elixir_lib)
            catch
              {:skip, _} -> :ok
            end

          case result do
            :ok -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      {out, _} ->
        {:error, "adb devices failed: #{out}"}
    end
  end

  defp device_otp_dir(serial, otp_arm64, otp_arm32) do
    {abi_out, _} =
      System.cmd("adb", ["-s", serial, "shell", "getprop", "ro.product.cpu.abi"],
        stderr_to_stdout: true
      )

    abi = String.trim(abi_out)
    otp_dir_for_abi(abi, otp_arm64, otp_arm32)
  end

  @doc "Returns the OTP directory for the given Android ABI string."
  @spec otp_dir_for_abi(String.t(), String.t(), String.t()) :: String.t()
  def otp_dir_for_abi("armeabi-v7a", _arm64, arm32), do: arm32
  def otp_dir_for_abi(_abi, arm64, _arm32), do: arm64

  defp push_otp_to_device(serial, bundle_id, app_data, otp_dir, elixir_lib) do
    adb = fn args -> System.cmd("adb", ["-s", serial | args], stderr_to_stdout: true) end

    {pm_out, _} = adb.(["shell", "pm", "list", "packages", bundle_id])

    unless String.contains?(pm_out, "package:#{bundle_id}") do
      DalaDev.Output.warn("  ⚠  #{serial}: #{bundle_id} not installed — skipping OTP push")

      throw({:skip, serial})
    end

    # Launch briefly so the app creates its files directory, then stop.
    adb.(["shell", "am", "start", "-n", "#{bundle_id}/.MainActivity"])
    :timer.sleep(2000)
    adb.(["shell", "am", "force-stop", bundle_id])
    :timer.sleep(500)

    case adb.(["root"]) do
      {out, 0} ->
        if out =~ "restarting" or out =~ "already running as root" do
          :timer.sleep(1000)
          push_otp_root(adb, app_data, otp_dir, elixir_lib)
        else
          push_otp_runas(serial, bundle_id, app_data, otp_dir, elixir_lib)
        end

      _ ->
        push_otp_runas(serial, bundle_id, app_data, otp_dir, elixir_lib)
    end
  end

  defp push_otp_root(adb, app_data, otp_dir, elixir_lib) do
    try do
      adb.(["shell", "mkdir -p #{app_data}/otp"])

      case adb.(["push", "#{otp_dir}/.", "#{app_data}/otp/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push OTP release failed: #{String.slice(out, -300, 300)}"})
      end

      adb.(["shell", "mkdir -p #{app_data}/otp/lib/elixir/ebin"])
      adb.(["shell", "mkdir -p #{app_data}/otp/lib/logger/ebin"])
      adb.(["shell", "mkdir -p #{app_data}/otp/lib/eex/ebin"])

      case adb.(["push", "#{elixir_lib}/elixir/ebin/.", "#{app_data}/otp/lib/elixir/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push elixir failed: #{String.slice(out, -300, 300)}"})
      end

      case adb.(["push", "#{elixir_lib}/logger/ebin/.", "#{app_data}/otp/lib/logger/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push logger failed: #{String.slice(out, -300, 300)}"})
      end

      case adb.(["push", "#{elixir_lib}/eex/ebin/.", "#{app_data}/otp/lib/eex/ebin/"]) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "push eex failed: #{String.slice(out, -300, 300)}"})
      end

      # Fix ownership so the app can read its own files.
      {uid_out, _} = adb.(["shell", "stat -c %u #{app_data}/.."])
      uid = String.trim(uid_out)
      if uid != "", do: adb.(["shell", "chown -R #{uid}:#{uid} #{app_data}"])

      :ok
    catch
      {:error, reason} -> {:error, reason}
    end
  end

  defp push_otp_runas(serial, bundle_id, app_data, otp_dir, elixir_lib) do
    stage_local = Path.join(System.tmp_dir!(), "dala_otp_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_otp.tar"

    try do
      tmp = Path.join(System.tmp_dir!(), "dala_otp_stage_#{serial}")
      File.rm_rf!(tmp)
      otp_tmp = Path.join(tmp, "otp")
      File.mkdir_p!(otp_tmp)

      System.cmd("cp", ["-r", "#{otp_dir}/.", otp_tmp], stderr_to_stdout: true)

      File.mkdir_p!(Path.join(otp_tmp, "lib/elixir/ebin"))
      File.mkdir_p!(Path.join(otp_tmp, "lib/logger/ebin"))
      File.mkdir_p!(Path.join(otp_tmp, "lib/eex/ebin"))

      System.cmd(
        "cp",
        ["-r", "#{elixir_lib}/elixir/ebin/.", Path.join(otp_tmp, "lib/elixir/ebin")],
        stderr_to_stdout: true
      )

      System.cmd(
        "cp",
        ["-r", "#{elixir_lib}/logger/ebin/.", Path.join(otp_tmp, "lib/logger/ebin")],
        stderr_to_stdout: true
      )

      System.cmd("cp", ["-r", "#{elixir_lib}/eex/ebin/.", Path.join(otp_tmp, "lib/eex/ebin")],
        stderr_to_stdout: true
      )

      # COPYFILE_DISABLE=1 prevents macOS from inserting ._<file> AppleDouble
      # sidecars into the archive (Toybox tar on Android can't chown to macOS UID).
      case System.cmd("tar", ["cf", stage_local, "-C", tmp, "otp"],
             env: [{"COPYFILE_DISABLE", "1"}],
             stderr_to_stdout: true
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "tar create failed: #{out}"})
      end

      case System.cmd("adb", ["-s", serial, "push", stage_local, stage_device],
             stderr_to_stdout: true
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "adb push failed: #{out}"})
      end

      # `2>/dev/null; true` — Toybox tar cannot chown files to macOS UID 501
      # and exits 1, but extraction succeeds. Suppress errors and always succeed.
      cmd =
        "run-as #{bundle_id} mkdir -p #{app_data} && " <>
          "run-as #{bundle_id} tar xf #{stage_device} -C #{app_data} 2>/dev/null; true"

      case System.cmd("adb", ["-s", serial, "shell", cmd], stderr_to_stdout: true) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "run-as tar failed: #{out}"})
      end

      System.cmd("adb", ["-s", serial, "shell", "rm -f #{stage_device}"], stderr_to_stdout: true)
      :ok
    catch
      {:error, reason} -> {:error, reason}
    after
      File.rm(stage_local)
      File.rm_rf(Path.join(System.tmp_dir!(), "dala_otp_stage_#{serial}"))
    end
  end

  defp parse_adb_serials(output) do
    DalaDev.Utils.parse_adb_devices_output(output)
  end

  # Filters a list of adb serials by `--device <id>`. The id is matched against
  # the serial directly, against an `IP:port` form (auto-strip `:5555`), and
  # against a bare IP for WiFi-adb devices. Returns all serials when device_id
  # is nil. Returns empty + warning if device_id matches no connected serial.
  @doc false
  @spec filter_serials([String.t()], String.t() | nil) :: [String.t()]
  defdelegate filter_serials(serials, id), to: DalaDev.Build.Targets

  # ── iOS ──────────────────────────────────────────────────────────────────────

  defp build_ios(cfg) do
    with :ok <- check_path(cfg[:dala_dir], "dala_dir"),
         :ok <- check_path(cfg[:elixir_lib], "elixir_lib"),
         {:ok, otp_root} <- DalaDev.OtpDownloader.ensure_ios_sim() do
      DalaDev.Output.info("  Building iOS simulator app...")

      env = [
        {"DALA_DIR", Path.expand(cfg[:dala_dir])},
        {"DALA_ELIXIR_LIB", Path.expand(cfg[:elixir_lib])},
        {"DALA_IOS_OTP_ROOT", otp_root}
      ]

      case System.cmd("bash", ["ios/build.sh"],
             env: env,
             stderr_to_stdout: true,
             into: IO.stream()
           ) do
        {_, 0} -> {:ok, "iOS"}
        {_, _} -> {:error, "iOS", "build.sh failed — check output above"}
      end
    else
      {:error, reason} -> {:error, "iOS", reason}
    end
  end

  # Physical iOS: compile for device SDK, bundle OTP, sign, install via devicectl.
  # Mirrors the dala_qa build_device.sh approach but driven from dala.exs config.
  #
  # Required dala.exs keys:
  #   ios_team_id        — Apple Developer Team ID (10-char alphanumeric)
  #   ios_sign_identity  — codesign identity string (from `security find-identity -v -p codesigning`)
  #   ios_profile_uuid   — provisioning profile UUID (filename without .mobileprovision)
  #
  # Optional dala.exs key:
  #   ios_epmd_build_src — path to an OTP tree that exposes EPMD source under
  #                        erts/epmd/src/ and iOS headers under erts/include/.
  #                        Defaults to the iOS-device OTP cache, which ships
  #                        these files starting with the post-(c) tarball.
  defp build_ios_physical(cfg, udid) do
    DalaDev.Output.info("  Building iOS app for physical device #{udid}...")

    with {:ok, cfg} <- check_device_signing_config(cfg),
         {:ok, otp_root} <- DalaDev.OtpDownloader.ensure_ios_device() do
      script = generate_build_device_sh(cfg, otp_root)
      script_path = "ios/build_device.sh"
      File.write!(script_path, script)
      File.chmod!(script_path, 0o755)

      env = build_device_env(cfg, otp_root)

      case System.cmd("bash", [script_path, udid],
             env: env,
             stderr_to_stdout: true,
             into: IO.stream()
           ) do
        {_, 0} -> {:ok, "iOS (device)"}
        {_, _} -> {:error, "iOS", "build_device.sh failed — check output above"}
      end
    else
      {:error, reason} -> {:error, "iOS", reason}
    end
  end

  # Returns {:ok, cfg_with_signing} or {:error, reason}.
  # Values already in dala.exs are kept; missing ones are auto-detected from the
  # keychain and provisioning profile directories. Fails with a clear message only
  # when auto-detection itself finds multiple candidates and can't pick one.
  defp check_device_signing_config(cfg) do
    bundle_id = cfg[:bundle_id]

    with {:ok, identity} <- resolve_sign_identity(cfg[:ios_sign_identity], cfg[:ios_team_id]),
         {:ok, {profile_uuid, team_id}} <-
           resolve_profile_uuid(cfg[:ios_profile_uuid], bundle_id, cfg[:ios_team_id]) do
      {:ok,
       cfg
       |> Keyword.put(:ios_sign_identity, identity)
       |> Keyword.put(:ios_team_id, team_id)
       |> Keyword.put(:ios_profile_uuid, profile_uuid)}
    end
  end

  # Resolves signing identity. Returns {:ok, identity} or {:error, reason}.
  defp resolve_sign_identity(identity, _team_id) when is_binary(identity), do: {:ok, identity}

  defp resolve_sign_identity(_identity, _team_id) do
    case System.cmd("security", ["find-identity", "-v", "-p", "codesigning"],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        identities =
          Regex.scan(Regex.compile!("\\d+\\) [0-9A-F]+ \"([^\"]+)\""), output)
          |> Enum.map(fn [_, full] -> full end)
          |> Enum.filter(&String.contains?(&1, "Apple Development"))
          |> Enum.uniq()

        case identities do
          [] ->
            {:error,
             """
             No Apple Development signing identity found in the keychain.

             One-time setup:
             1. Open Xcode → Settings → Accounts → add your Apple ID
             2. Select your team → click "Download Manual Profiles"
             3. Close Xcode

             This installs a development certificate into your Keychain so dala
             can sign device builds without Xcode.
             """}

          [identity] ->
            DalaDev.Output.info("  Auto-detected signing identity: #{identity}")

            {:ok, identity}

          many ->
            choices = Enum.map_join(many, "\n", &"    #{&1}")

            {:error,
             """
             Multiple signing identities found — add ios_sign_identity to dala.exs:

                 config :dala_dev,
                   ios_sign_identity: "Apple Development: you@example.com (XXXXXXXXXX)"

             Available identities:
             #{choices}
             """}
        end

      {out, _} ->
        {:error, "security find-identity failed: #{out}"}
    end
  end

  # Resolves provisioning profile UUID + team ID from profiles on disk.
  # Returns {:ok, {uuid, team_id}} or {:error, reason}.
  # Team ID is read from the profile itself (more reliable than parsing the cert string).
  defp resolve_profile_uuid(uuid, _bundle_id, team_id)
       when is_binary(uuid) and is_binary(team_id),
       do: {:ok, {uuid, team_id}}

  defp resolve_profile_uuid(uuid, bundle_id, _team_id) do
    profile_dirs = [
      Path.expand("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
      Path.expand("~/Library/MobileDevice/Provisioning Profiles")
    ]

    all_profiles =
      Enum.flat_map(profile_dirs, &Path.wildcard(Path.join(&1, "*.mobileprovision")))
      |> Enum.flat_map(&parse_mobileprovision/1)

    # Prefer exact bundle ID match; fall back to wildcard profiles (app_id "TEAMID.*")
    exact_profiles =
      Enum.filter(all_profiles, fn {_u, app_id, _team} ->
        String.ends_with?(app_id, ".#{bundle_id}")
      end)

    profiles =
      if exact_profiles != [] do
        exact_profiles
      else
        Enum.filter(all_profiles, fn {_u, app_id, _team} ->
          String.ends_with?(app_id, ".*")
        end)
      end

    candidates =
      if is_binary(uuid) do
        Enum.filter(profiles, fn {u, _, _} -> u == uuid end)
      else
        profiles
      end

    case candidates do
      [] ->
        {:error,
         """
         No provisioning profile found for bundle ID '#{bundle_id}'.

         One-time setup (only needed once per machine):
         1. Open Xcode
         2. Xcode → Settings → Accounts → add your Apple ID if not already listed
         3. Select your team → click "Download Manual Profiles"
         4. Close Xcode — you won't need to open it again

         After that, `mix dala.deploy --native` will find the profile automatically.

         If the bundle ID is not yet registered in your developer account:
             open https://developer.apple.com/account/resources/identifiers/list
         """}

      [{found_uuid, app_id, team}] ->
        unless is_binary(uuid) do
          DalaDev.Output.info(
            "  Auto-detected provisioning profile: #{found_uuid} (team #{team})"
          )
        end

        if String.ends_with?(app_id, ".*") do
          DalaDev.Output.info(
            "    (using wildcard profile — run `mix dala.provision` to create a dedicated profile for #{bundle_id})"
          )
        end

        {:ok, {found_uuid, team}}

      many ->
        choices = Enum.map_join(many, "\n", fn {u, app_id, _} -> "    #{u}  (#{app_id})" end)

        {:error,
         """
         Multiple provisioning profiles match '#{bundle_id}' — add ios_profile_uuid to dala.exs:

             config :dala_dev, ios_profile_uuid: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

         Matching profiles:
         #{choices}
         """}
    end
  end

  # Parses a .mobileprovision file (DER-wrapped plist) and returns [{uuid, app_id, team_id}].
  # The plist XML is embedded as plain text inside the DER envelope.
  defp parse_mobileprovision(path) do
    with {:ok, data} <- File.read(path),
         {s, _} <- :binary.match(data, "<?xml"),
         {e, len} <- :binary.match(data, "</plist>") do
      xml = binary_part(data, s, e - s + len)
      uuid_match = Regex.run(Regex.compile!("<key>UUID</key>\\s*<string>([^<]+)</string>"), xml)

      bundle_match =
        Regex.run(
          Regex.compile!("<key>application-identifier</key>\\s*<string>([^<]+)</string>"),
          xml
        )

      team_match =
        Regex.run(
          Regex.compile!("<key>TeamIdentifier</key>\\s*<array>\\s*<string>([^<]+)</string>"),
          xml
        )

      case {uuid_match, bundle_match, team_match} do
        {[_, u], [_, b], [_, t]} -> [{String.trim(u), String.trim(b), String.trim(t)}]
        _ -> []
      end
    else
      _ -> []
    end
  end

  defp build_device_env(cfg, otp_root) do
    app_atom = Mix.Project.config()[:app]
    app_name = app_atom |> to_string() |> Macro.camelize()
    app_module = to_string(app_atom)
    elixir_lib = DalaDev.Build.Config.resolve_elixir_lib(cfg[:elixir_lib])
    # The iOS device OTP cache (under ~/.dala/cache/otp-ios-device-<hash>/) ships
    # the EPMD source files needed for static EPMD compilation, so the cache dir
    # itself is the EPMD build root. The `ios_epmd_build_src` config remains as
    # an escape hatch for advanced users pointing at a custom OTP tree.
    epmd_src = cfg[:ios_epmd_build_src] || otp_root

    [
      {"DALA_DIR", Path.expand(cfg[:dala_dir])},
      {"DALA_ELIXIR_LIB", Path.expand(elixir_lib)},
      {"DALA_IOS_DEVICE_OTP_ROOT", otp_root},
      {"DALA_IOS_EPMD_BUILD_SRC", epmd_src},
      {"DALA_IOS_BUNDLE_ID", cfg[:bundle_id]},
      {"DALA_IOS_TEAM_ID", cfg[:ios_team_id]},
      {"DALA_IOS_SIGN_IDENTITY", cfg[:ios_sign_identity]},
      {"DALA_IOS_PROFILE_UUID", cfg[:ios_profile_uuid]},
      {"DALA_APP_NAME", app_name},
      {"DALA_APP_MODULE", app_module}
    ]
  end

  defp generate_build_device_sh(_cfg, _otp_root), do: DalaDev.Build.Ios.Script.build_device_sh()

  @doc """
  Returns the UDID of the sole connected physical iOS device, or nil.
  When exactly one physical device is connected, it can be used automatically.
  With zero or 2+ physical devices, returns nil.
  """
  @spec detect_physical_ios() :: String.t() | nil
  defdelegate detect_physical_ios(), to: DalaDev.Build.Targets

  @doc """
  When `--device <id>` is given, narrow `platforms` to just the platform
  the device lives on. Drops Android when the id resolves to an iOS
  device (sim or physical), drops iOS otherwise.

  Public so `mix dala.deploy` can apply the same narrowing before calling
  `DalaDev.Deployer.deploy_all/1` — otherwise the deployer's per-platform
  `filter_by_device_id` complains "No device matched" against the
  irrelevant platform even though the build itself was correctly
  targeted.

  Returns `platforms` unchanged when `device_id` is nil.
  """
  @spec narrow_platforms_for_device([atom()], String.t() | nil) :: [atom()]
  defdelegate narrow_platforms_for_device(platforms, device_id), to: DalaDev.Build.Targets

  @doc """
  Variant that takes an iOS-discovery function so tests (and other
  callers that already have the device list in hand) can avoid the
  network-bound `IOS.list_devices/0` LAN scan.

  The lister is called at most once per invocation; both `ios_device?`
  and the physical-UDID format fallback consume the same result.
  """
  @spec narrow_platforms_for_device([atom()], String.t() | nil, (-> [DalaDev.Device.t()])) ::
          [atom()]
  defdelegate narrow_platforms_for_device(platforms, device_id, lister),
    to: DalaDev.Build.Targets

  @doc false
  @spec ios_build_targets(%{
          toolchain: boolean(),
          sim_script: boolean(),
          physical_udid: String.t() | nil,
          all_devices: boolean()
        }) :: [:physical | :sim]
  defdelegate ios_build_targets(map), to: DalaDev.Build.Targets

  # ── Toolchain availability ──────────────────────────────────────────────────

  @doc """
  Returns true when the Android build toolchain looks usable from the given
  project directory. Three signals must all be present:

    1. `adb` is on PATH (build needs it to install the APK after Gradle)
    2. `<project_dir>/android/local.properties` exists and sets `sdk.dir`
    3. The directory `sdk.dir` points at exists on disk

  Returns false otherwise so the deploy can skip Android cleanly instead of
  failing late inside Gradle. Pure of side effects.
  """
  @spec android_toolchain_available?(String.t()) :: boolean()
  defdelegate android_toolchain_available?(project_dir \\ File.cwd!()),
    to: DalaDev.Build.Targets

  @doc """
  Returns true when an iOS build is feasible: macOS host with `xcrun`
  installed. Linux/Windows always returns false. Pure of side effects.
  """
  @spec ios_toolchain_available?() :: boolean()
  defdelegate ios_toolchain_available?(), to: DalaDev.Build.Targets

  @doc false
  @spec read_sdk_dir(String.t()) :: {:ok, String.t()} | :error
  defdelegate read_sdk_dir(project_dir), to: DalaDev.Build.Config

  defp adb_available?, do: DalaDev.Utils.adb_available?()

  defp macos?, do: match?({:unix, :darwin}, :os.type())

  defp warn_skipped_android do
    DalaDev.Output.warn("  ⚠  Skipping Android build — toolchain not detected")

    cond do
      not adb_available?() ->
        DalaDev.Output.info("     `adb` not found on PATH. Install Android Studio (it bundles")
        DalaDev.Output.info("     adb) or platform-tools, then re-run.")

      not File.exists?(Path.join(["android", "local.properties"])) ->
        DalaDev.Output.info("     android/local.properties is missing. Run `mix dala.install`")
        DalaDev.Output.info("     to generate it (auto-detects ANDROID_HOME / Android Studio).")

      true ->
        DalaDev.Output.info("     android/local.properties has no `sdk.dir` set. Either:")
        DalaDev.Output.info("       export ANDROID_HOME=/path/to/android/sdk && mix dala.install")
        DalaDev.Output.info("     or edit android/local.properties and add a sdk.dir= line.")
    end
  end

  defp warn_skipped_ios do
    DalaDev.Output.warn("  ⚠  Skipping iOS build — Xcode command-line tools not detected")

    if macos?() do
      DalaDev.Output.info("     Install Xcode and run `xcode-select --install`, then re-run.")
    else
      DalaDev.Output.info("     iOS builds require macOS.")
    end
  end

  # ── Config ───────────────────────────────────────────────────────────────────

  @doc false
  @spec __load_config__() :: keyword()
  def __load_config__, do: DalaDev.Build.Config.load_config()

  @doc false
  # Test seam: same as `__load_config__/0` but reads config from an explicit
  # project directory, so tests don't have to mutate the VM-global CWD.
  @spec __load_config_in__(String.t()) :: keyword()
  def __load_config_in__(project_dir), do: DalaDev.Build.Config.load_config(project_dir)

  @doc false
  @spec __resolve_elixir_lib__(term()) :: String.t()
  def __resolve_elixir_lib__(configured), do: DalaDev.Build.Config.resolve_elixir_lib(configured)

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp check_path(path, key) do
    expanded = if is_binary(path), do: Path.expand(path), else: path

    cond do
      is_nil(path) or path =~ "/path/to/" ->
        {:error, "#{key} not configured in dala.exs — run `mix dala.doctor` for setup help"}

      not File.exists?(expanded) ->
        {:error, "#{key} path not found: #{path} — run `mix dala.doctor` to diagnose"}

      true ->
        :ok
    end
  end

  defp cp(src, dest) do
    System.cmd("cp", [src, dest], stderr_to_stdout: true)
  end
end
