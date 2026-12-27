defmodule DalaDev.Deploy.Android do
  @moduledoc false

  alias DalaDev.Device
  alias DalaDev.Discovery.Android, as: AndroidDiscovery

  @android_activity ".MainActivity"

  defp app_name, do: Mix.Project.config()[:app] |> to_string()
  defp bundle_id, do: DalaDev.Config.bundle_id()
  defp android_package, do: bundle_id()
  defp android_app_data, do: "/data/data/#{android_package()}/files"
  defp android_beams_dir, do: "#{android_app_data()}/otp/#{app_name()}"

  # ── Android ─────────────────────────────────────────────────────────────────

  def deploy(%Device{serial: serial} = device, beam_dirs, opts) do
    restart = Keyword.get(opts, :restart, true)
    dist_port = Keyword.get(opts, :dist_port, 9100)
    beam_flags = Keyword.get(opts, :beam_flags, nil)
    pkg = android_package()

    {pm_out, _} =
      System.cmd("adb", ["-s", serial, "shell", "pm", "list", "packages", pkg],
        stderr_to_stdout: true
      )

    if not String.contains?(pm_out, "package:#{pkg}") do
      {:error,
       "#{pkg} is not installed on #{device.name || serial} — skipping (ABI mismatch or missing install)"}
    else
      case ensure_erts_on_device(serial, pkg) do
        :ok ->
          case push_beams_android(serial, beam_dirs) do
            :ok ->
              sync_elixir_stdlib_android(serial)
              write_beam_flags_android(serial, beam_flags)
              setup_exqlite_android(serial)
              setup_app_priv_android(serial)
              if restart, do: restart_android(serial, dist_port: dist_port)
              {:ok, device}

            {:error, reason} ->
              {:error, reason}
          end

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  # Verify the OTP runtime (erts-X.Y/bin/erl_child_setup) is present on
  # the device. Without this, the BEAM can't start — symlinks fail with
  # ENOENT, the app crashes immediately. This typically happens when the
  # device wasn't connected during a previous `mix dala.deploy --native`.
  #
  # Returns :ok if ERTS is present, {:error, message} with a helpful hint
  # if missing.
  defp ensure_erts_on_device(serial, pkg) do
    # The wildcard must be expanded *inside* the run-as sandbox — `run-as`
    # itself does not invoke a shell, and the outer adb-shell shell can't
    # see /data/data/<pkg>/, so a literal "erts-*" gets passed to ls if we
    # don't wrap with `sh -c` here.
    cmd =
      "run-as #{pkg} sh -c 'ls /data/data/#{pkg}/files/otp/erts-*/bin/erl_child_setup' 2>&1"

    case run_adb(["-s", serial, "shell", cmd]) do
      {:ok, out} ->
        if String.contains?(out, "No such file") or String.contains?(out, "not found") do
          {:error, erts_missing_message(serial, pkg)}
        else
          :ok
        end

      _ ->
        # adb shell failed entirely — let the deploy proceed and fail later
        # if needed; this check is best-effort.
        :ok
    end
  end

  defp erts_missing_message(serial, pkg) do
    """
    OTP runtime missing on device #{serial}.

    The app is installed, but /data/data/#{pkg}/files/otp/erts-*/bin/ is
    empty. Without ERTS the BEAM can't start (you'll see "symlink
    erl_child_setup failed: No such file or directory" in logcat).

    This usually means the device wasn't connected during a previous
    `mix dala.deploy --native`. Provision it now:

      mix dala.deploy --native --device #{serial}

    That rebuilds the APK and pushes the right OTP for this device's ABI.
    Subsequent `mix dala.deploy` runs (without --native) will work normally.
    """
  end

  # If the Elixir stdlib on the device was installed by a different Elixir version
  # than the host (e.g. after `asdf` upgrade), regex literals and other stdlib
  # internals will be incompatible. Detect the mismatch and push updated BEAMs.
  defp sync_elixir_stdlib_android(serial) do
    host_vsn = System.version()
    pkg = android_package()
    app_data = android_app_data()
    elixir_app = "#{app_data}/otp/lib/elixir/ebin/elixir.app"

    device_vsn =
      case run_adb(["-s", serial, "shell", "run-as #{pkg} cat #{elixir_app}"]) do
        {:ok, content} ->
          case Regex.run(Regex.compile!("\\{vsn,\"([^\"]+)\"\\}"), content) do
            [_, v] -> v
            _ -> nil
          end

        _ ->
          nil
      end

    if device_vsn != host_vsn do
      DalaDev.Output.warn(
        "* Elixir version mismatch (device: #{device_vsn || "unknown"}, host: #{host_vsn}) — syncing stdlib..."
      )

      elixir_lib = :code.lib_dir(:elixir) |> to_string() |> Path.dirname()

      rooted? =
        case run_adb(["-s", serial, "root"]) do
          {:ok, out} when is_binary(out) ->
            if out =~ "restarting" or out =~ "already running as root" do
              :timer.sleep(600)
              true
            else
              false
            end

          _ ->
            false
        end

      if rooted? do
        Enum.each([:elixir, :logger, :eex], fn app ->
          src = Path.join(elixir_lib, "#{app}/ebin")
          dst = "#{app_data}/otp/lib/#{app}/ebin"

          if File.dir?(src) do
            run_adb(["-s", serial, "shell", "mkdir -p #{dst}"])
            run_adb(["-s", serial, "push", "#{src}/.", "#{dst}/"])
          end
        end)
      else
        sync_elixir_stdlib_android_runas(serial, pkg, app_data, elixir_lib)
      end

      DalaDev.Output.success("Elixir stdlib synced to #{host_vsn}")
    end
  end

  # Non-rooted path: stage elixir/logger/eex ebin into a tar on /data/local/tmp,
  # then extract into the app sandbox via `run-as`. Files created by run-as are
  # owned by the app user so they can be overwritten on the next sync.
  defp sync_elixir_stdlib_android_runas(serial, pkg, app_data, elixir_lib) do
    stage_local = Path.join(System.tmp_dir!(), "dala_elixir_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_elixir.tar"

    try do
      tmp = Path.join(System.tmp_dir!(), "dala_elixir_stage_#{serial}")
      File.rm_rf!(tmp)

      for app <- [:elixir, :logger, :eex] do
        src = Path.join(elixir_lib, "#{app}/ebin")

        if File.dir?(src) do
          dst = Path.join(tmp, "#{app}/ebin")
          File.mkdir_p!(dst)
          System.cmd("cp", ["-r", "#{src}/.", dst], stderr_to_stdout: true)
        end
      end

      System.cmd("tar", ["cf", stage_local, "-C", tmp, "."],
        env: [{"COPYFILE_DISABLE", "1"}],
        stderr_to_stdout: true
      )

      run_adb(["-s", serial, "push", stage_local, stage_device])

      # Extract relative to otp/lib/ so elixir/ebin, logger/ebin, eex/ebin land correctly.
      cmd =
        "run-as #{pkg} tar xf #{stage_device} -C #{app_data}/otp/lib 2>/dev/null; true"

      run_adb(["-s", serial, "shell", cmd])
      run_adb(["-s", serial, "shell", "rm -f #{stage_device}"])
    after
      File.rm(stage_local)
      File.rm_rf(Path.join(System.tmp_dir!(), "dala_elixir_stage_#{serial}"))
    end
  end

  defp write_beam_flags_android(_serial, nil), do: :ok

  defp write_beam_flags_android(serial, flags) do
    beams_dir = android_beams_dir()
    tmp = Path.join(System.tmp_dir!(), "dala_beam_flags_#{serial}")
    File.write!(tmp, flags)

    case System.cmd(
           "adb",
           ["-s", serial, "shell", "run-as", android_package(), "test", "-d", beams_dir],
           stderr_to_stdout: true
         ) do
      {_, 0} ->
        System.cmd("adb", ["-s", serial, "push", tmp, "#{beams_dir}/dala_beam_flags"],
          stderr_to_stdout: true
        )

      _ ->
        :ok
    end

    File.rm(tmp)
    :ok
  end

  # Ensure exqlite lives in $OTP_ROOT/lib/exqlite-VERSION/{ebin,priv} so that
  # the OTP boot-time lib scan registers a correct lib_dir for the application.
  # Without this, code:lib_dir(:exqlite) returns {:error, :bad_name} and exqlite's
  # NIF on_load callback (which calls :code.priv_dir(:exqlite)) fails.
  # dala_beam.c creates the sqlite3_nif.so symlink in priv/ at runtime (it knows
  # the APK-hash-dependent nativeLibraryDir; we don't at deploy time).
  defp setup_exqlite_android(serial) do
    with vsn when is_binary(vsn) <- exqlite_version(),
         exqlite_ebin when exqlite_ebin != nil <-
           Path.wildcard("_build/dev/lib/exqlite/ebin") |> List.first() do
      app_data = android_app_data()
      exqlite_lib = "#{app_data}/otp/lib/exqlite-#{vsn}"

      rooted? =
        case run_adb(["-s", serial, "root"]) do
          {:ok, out} -> out =~ "restarting" or out =~ "already running as root"
          _ -> false
        end

      if rooted? do
        pkg = android_package()
        :timer.sleep(600)
        run_adb(["-s", serial, "shell", "mkdir -p #{exqlite_lib}/ebin #{exqlite_lib}/priv"])
        run_adb(["-s", serial, "push", "#{Path.expand(exqlite_ebin)}/.", "#{exqlite_lib}/ebin/"])
        # Read label from cache/ (has full s0:cXXX,cYYY MCS categories on Android 15),
        # not files/ which carries a bare s0 label.
        run_adb([
          "-s",
          serial,
          "shell",
          "chcon -hR $(stat -c %C /data/data/#{pkg}/cache) #{app_data}/otp/lib/exqlite-#{vsn}"
        ])

        create_exqlite_nif_symlink(serial, exqlite_lib, :rooted)
      else
        push_exqlite_runas(serial, exqlite_ebin, exqlite_lib)
      end
    else
      # exqlite not present or version unknown — skip silently
      _ -> :ok
    end
  end

  # Push the app's priv/ directory to {beams_dir}/priv/ on the device so that
  # migration .exs files are available at runtime.
  #
  # WHY THIS IS NECESSARY
  #
  # Ecto.Migrator locates migration files via :code.priv_dir(app), which looks
  # up the app's OTP lib directory ($OTP_ROOT/lib/APP-VERSION/ebin/). Dala apps
  # are deployed as flat .beam files in a -pa directory — there is no versioned
  # lib structure — so :code.priv_dir/1 returns {error, bad_name}. When that
  # happens Ecto.Migrator.run silently finds zero migrations and logs "Migrations
  # already up" without creating any tables.
  #
  # The fix has two parts:
  #   1. This function pushes priv/ to {beams_dir}/priv/ on the device.
  #   2. dala_beam.c sets DALA_BEAMS_DIR=beams_dir before erl_start so app code
  #      can call Ecto.Migrator.run(repo, beams_dir <> "/priv/repo/migrations", ...)
  #      with an explicit path instead of relying on :code.priv_dir/1.
  #
  # PERMISSION TRAP: chmod -R 755 is not optional.
  #
  # `mkdir -p` executed via `adb root` shell creates directories owned by
  # system:system with mode drwxrwx--x (owner=rwx, group=rwx, other=--x).
  # The BEAM process runs as the app user (u0_a0), which is "other" relative to
  # system:system, so it gets only --x (traverse, no read). Path.wildcard calls
  # opendir(3) on the directory, which requires read permission (r bit). Without
  # it, wildcard returns [] even though the .exs file is right there — and Ecto
  # again logs "Migrations already up". chmod -R 755 gives world-readable
  # directories (r-x for other) while keeping files at their pushed permissions.
  defp setup_app_priv_android(serial) do
    local_priv = Path.join(File.cwd!(), "priv")

    if File.dir?(local_priv) do
      device_priv = "#{android_beams_dir()}/priv"

      rooted? =
        case run_adb(["-s", serial, "root"]) do
          {:ok, out} -> out =~ "restarting" or out =~ "already running as root"
          _ -> false
        end

      if rooted? do
        :timer.sleep(600)
        run_adb(["-s", serial, "shell", "mkdir -p #{device_priv}"])
        run_adb(["-s", serial, "push", "#{Path.expand(local_priv)}/.", "#{device_priv}/"])
        # Make directories world-readable. mkdir as root creates them system:system
        # drwxrwx--x; the app process (other) gets only --x → Path.wildcard returns
        # [] → migrations silently skipped. See comment above for the full story.
        run_adb(["-s", serial, "shell", "chmod -R 755 #{device_priv}"])
        # Fix SELinux MCS categories so the app can actually open the files.
        # Read label from cache/ (full s0:cXXX,cYYY) not files/ (bare s0 on Android 15).
        run_adb([
          "-s",
          serial,
          "shell",
          "chcon -hR $(stat -c %C /data/data/#{android_package()}/cache) #{android_beams_dir()}"
        ])
      else
        push_priv_android_runas(serial, local_priv, device_priv)
      end
    end

    :ok
  end

  # Non-rooted path: stage priv/ into a tar on /data/local/tmp (world-writable),
  # then extract into the app sandbox via `run-as`. Files created by run-as are
  # owned by the app user (u0_a0) so no chmod is needed — the app can read its
  # own files without any extra permission fixup.
  defp push_priv_android_runas(serial, local_priv, device_priv) do
    stage_local = Path.join(System.tmp_dir!(), "dala_priv_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_priv.tar"

    try do
      # Tar with priv/ as the top-level entry; extract relative to beams_dir so
      # the result lands at {beams_dir}/priv/repo/migrations/... etc.
      case System.cmd(
             "tar",
             ["cf", stage_local, "-C", Path.dirname(local_priv), Path.basename(local_priv)],
             env: [{"COPYFILE_DISABLE", "1"}],
             stderr_to_stdout: true
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "tar create failed: #{out}"})
      end

      case run_adb(["-s", serial, "push", stage_local, stage_device]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "adb push failed: #{r}"})
      end

      run_adb(["-s", serial, "shell", "run-as #{android_package()} mkdir -p #{device_priv}"])

      cmd =
        "run-as #{android_package()} tar xf #{stage_device} -C #{android_beams_dir()} 2>/dev/null; true"

      case run_adb(["-s", serial, "shell", cmd]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "run-as tar failed: #{r}"})
      end

      run_adb(["-s", serial, "shell", "rm -f #{stage_device}"])
    catch
      {:error, reason} ->
        DalaDev.Output.warn("    (warning: priv push failed: #{reason})")
    after
      File.rm(stage_local)
    end
  end

  defp push_exqlite_runas(serial, exqlite_ebin, exqlite_lib) do
    stage_local = Path.join(System.tmp_dir!(), "dala_exqlite_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_exqlite.tar"
    tmp = Path.join(System.tmp_dir!(), "dala_exqlite_stage_#{serial}")

    try do
      File.rm_rf!(tmp)
      File.mkdir_p!(Path.join(tmp, "ebin"))
      File.mkdir_p!(Path.join(tmp, "priv"))

      System.cmd("cp", ["-r", "#{exqlite_ebin}/.", Path.join(tmp, "ebin")],
        stderr_to_stdout: true
      )

      # Tar with ebin/ and priv/ as top-level entries; extract to exqlite_lib/.
      case System.cmd("tar", ["cf", stage_local, "-C", tmp, "."],
             env: [{"COPYFILE_DISABLE", "1"}],
             stderr_to_stdout: true
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "tar create failed: #{out}"})
      end

      case run_adb(["-s", serial, "push", stage_local, stage_device]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "adb push failed: #{r}"})
      end

      cmd =
        "run-as #{android_package()} mkdir -p #{exqlite_lib}/ebin #{exqlite_lib}/priv && " <>
          "run-as #{android_package()} tar xf #{stage_device} -C #{exqlite_lib}/ 2>/dev/null; true"

      case run_adb(["-s", serial, "shell", cmd]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "run-as tar failed: #{r}"})
      end

      run_adb(["-s", serial, "shell", "rm -f #{stage_device}"])
      create_exqlite_nif_symlink(serial, exqlite_lib, :runas)
      :ok
    catch
      {:error, reason} ->
        DalaDev.Output.warn("    (warning: exqlite lib setup failed: #{reason})")
        :ok
    after
      File.rm(stage_local)
      File.rm_rf(tmp)
    end
  end

  # Create sqlite3_nif.so symlink in the exqlite priv dir pointing at the APK's
  # native lib. Uses `pm path` to locate the APK (its parent dir contains lib/arm64/).
  # On non-rooted devices we use `run-as` since the priv dir is in the app sandbox.
  defp create_exqlite_nif_symlink(serial, exqlite_lib, mode) do
    case run_adb(["-s", serial, "shell", "pm path #{android_package()}"]) do
      {:ok, path_out} ->
        # path_out looks like: "package:/data/app/~~hash==/com.pkg-hash==/base.apk"
        apk_path = path_out |> String.trim() |> String.replace_prefix("package:", "")
        native_lib_dir = apk_path |> Path.dirname() |> Path.join("lib/arm64")
        nif_target = "#{native_lib_dir}/libsqlite3_nif.so"
        nif_link = "#{exqlite_lib}/priv/sqlite3_nif.so"

        cmd =
          case mode do
            :runas -> "run-as #{android_package()} ln -sf #{nif_target} #{nif_link}"
            :rooted -> "ln -sf #{nif_target} #{nif_link}"
          end

        case run_adb(["-s", serial, "shell", cmd]) do
          {:ok, _} -> :ok
          {:error, e} -> DalaDev.Output.warn("    (warning: exqlite NIF symlink failed: #{e})")
        end

      _ ->
        DalaDev.Output.warn("    (warning: pm path failed — exqlite NIF symlink skipped)")
    end
  end

  defp exqlite_version do
    # Try mix.lock first (most reliable)
    with {:ok, lock} <- File.read("mix.lock"),
         [_, vsn] <- Regex.run(Regex.compile!("\"exqlite\"[^\"]*\"(\\d+\\.\\d+\\.\\d+)\""), lock) do
      vsn
    else
      _ ->
        # Fall back to .app file
        case Path.wildcard("_build/dev/lib/exqlite/ebin/exqlite.app") do
          [app_file | _] ->
            case File.read(app_file) do
              {:ok, content} ->
                case Regex.run(Regex.compile!("\\{vsn,\"([^\"]+)\"\\}"), content) do
                  [_, vsn] -> vsn
                  _ -> nil
                end

              _ ->
                nil
            end

          [] ->
            nil
        end
    end
  end

  defp push_beams_android(serial, beam_dirs) do
    # Try adb root first (works on emulators and eng builds).
    # Check the output text — non-rooted devices return exit 0 with
    # "cannot run as root in production builds".
    rooted? =
      case run_adb(["-s", serial, "root"]) do
        {:ok, out} -> out =~ "restarting" or out =~ "already running as root"
        _ -> false
      end

    if rooted? do
      :timer.sleep(600)
      run_adb(["-s", serial, "shell", "mkdir -p #{android_beams_dir()}"])

      result =
        Enum.reduce_while(beam_dirs, :ok, fn dir, _ ->
          case run_adb(["-s", serial, "push", "#{Path.expand(dir)}/.", "#{android_beams_dir()}/"]) do
            {:ok, _} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, "push failed: #{reason}"}}
          end
        end)

      # Fix SELinux MCS categories on pushed files. adb push (as root) labels
      # files with root's categories; restorecon only fixes the type, not MCS.
      # Read label from cache/ (full s0:cXXX,cYYY) not files/ (bare s0 on Android 15).
      run_adb([
        "-s",
        serial,
        "shell",
        "chcon -hR $(stat -c %C /data/data/#{android_package()}/cache) #{android_app_data()}/otp"
      ])

      result
    else
      # Fall back to run-as tar (non-rooted physical devices).
      push_beams_android_runas(serial, beam_dirs)
    end
  end

  defp push_beams_android_runas(serial, beam_dirs) do
    stage_local = System.tmp_dir!() |> Path.join("dala_beams_#{serial}.tar")
    stage_device = "/data/local/tmp/dala_beams.tar"

    try do
      tmp = Path.join(System.tmp_dir!(), "dala_beam_stage_#{serial}")
      File.rm_rf!(tmp)
      File.mkdir_p!(tmp)

      Enum.each(beam_dirs, fn dir ->
        System.cmd("cp", ["-r", "#{dir}/.", tmp], stderr_to_stdout: true)
      end)

      # Archive from inside tmp so there is no top-level wrapper directory.
      # BusyBox/Toybox tar (Android ≤11) does not support --strip-components, so
      # we avoid needing it by using `tar cf ... -C tmp .`.
      # COPYFILE_DISABLE=1 prevents macOS from adding ._<file> AppleDouble
      # sidecars into the archive.
      case System.cmd("tar", ["cf", stage_local, "-C", tmp, "."],
             env: [{"COPYFILE_DISABLE", "1"}],
             stderr_to_stdout: true
           ) do
        {_, 0} -> :ok
        {out, _} -> throw({:error, "tar create failed: #{out}"})
      end

      case run_adb(["-s", serial, "push", stage_local, stage_device]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "adb push failed: #{r}"})
      end

      run_adb([
        "-s",
        serial,
        "shell",
        "run-as #{android_package()} mkdir -p #{android_beams_dir()}"
      ])

      # Redirect stderr and always exit 0: Android's Toybox tar cannot chown to
      # macOS UID 501 and exits 1, but the files are extracted correctly.
      cmd =
        "run-as #{android_package()} tar xf #{stage_device} -C #{android_beams_dir()}/ 2>/dev/null; true"

      case run_adb(["-s", serial, "shell", cmd]) do
        {:ok, _} -> :ok
        {:error, r} -> throw({:error, "run-as tar failed: #{r}"})
      end

      run_adb(["-s", serial, "shell", "rm -f #{stage_device}"])
      :ok
    catch
      {:error, reason} -> {:error, reason}
    after
      File.rm(stage_local)
    end
  end

  defp restart_android(serial, opts) do
    dist_port = Keyword.get(opts, :dist_port, 9100)
    node_suffix = Keyword.get(opts, :node_suffix) || AndroidDiscovery.device_node_suffix(serial)
    run_adb(["-s", serial, "shell", "am", "force-stop", android_package()])
    # Heal SELinux MCS category mismatch before start — APK reinstall changes
    # the app's category but leaves OTP files with stale labels.
    # Read label from cache/ (full s0:cXXX,cYYY) not files/ (bare s0 on Android 15).
    run_adb([
      "-s",
      serial,
      "shell",
      "chcon -hR $(stat -c %C /data/data/#{android_package()}/cache) #{android_app_data()}/otp"
    ])

    :timer.sleep(300)

    run_adb([
      "-s",
      serial,
      "shell",
      "am",
      "start",
      "-n",
      "#{android_package()}/#{@android_activity}",
      "--ei",
      "dala_dist_port",
      to_string(dist_port),
      "--es",
      "dala_node_suffix",
      node_suffix
    ])

    :ok
  end


  defp run_adb(args) do
    DalaDev.Cmd.run("adb", args, stderr_to_stdout: true)
  end
end
