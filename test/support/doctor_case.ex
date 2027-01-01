defmodule DalaDev.DoctorCase do
  @moduledoc """
  Shared setup and fixtures for doctor and doctor-task tests.

  Provides isolated temp projects, environment overrides (`DALA_CACHE_DIR`,
  `ANDROID_HOME`, `ANDROID_SDK_ROOT`), process-dictionary doctor seams, and
  helpers for capturing stdout/stderr while allowing `Mix.Error` assertions.
  """

  defmacro __using__(_opts) do
    quote do
      use ExUnit.Case, async: false
      import DalaDev.DoctorCase

      setup do
        DalaDev.DoctorCase.doctor_setup()
      end
    end
  end

  def doctor_setup do
    cwd = File.cwd!()

    tmp =
      Path.join(System.tmp_dir!(), "dala_doctor_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)

    prev_cache = System.get_env("DALA_CACHE_DIR")
    prev_ah = System.get_env("ANDROID_HOME")
    prev_asr = System.get_env("ANDROID_SDK_ROOT")

    System.put_env("DALA_CACHE_DIR", Path.join(tmp, "cache"))
    System.put_env("ANDROID_HOME", Path.join(tmp, "sdk"))
    System.put_env("ANDROID_SDK_ROOT", Path.join(tmp, "sdk"))
    File.mkdir_p!(Path.join(tmp, "sdk"))

    prev_quiet = DalaDev.Output.quiet?()
    prev_json = DalaDev.Output.json?()
    prev_verbose = DalaDev.Output.verbose?()
    DalaDev.Output.configure(quiet: false, json: false, verbose: false)

    ExUnit.Callbacks.on_exit(fn ->
      File.cd!(cwd)
      Process.delete(:dala_doctor_sys_cmd)
      Process.delete(:dala_doctor_find_exe)

      DalaDev.Output.configure(
        quiet: prev_quiet,
        json: prev_json,
        verbose: prev_verbose
      )

      restore_env("DALA_CACHE_DIR", prev_cache)
      restore_env("ANDROID_HOME", prev_ah)
      restore_env("ANDROID_SDK_ROOT", prev_asr)
      File.rm_rf!(tmp)
    end)

    %{tmp: tmp}
  end

  @doc """
  Creates a healthy fake Mix project with dala.exs, deps, compiled BEAMs,
  Android/iOS scaffolds, and cached Android + iOS simulator OTP runtimes.

  Options:
    * `:dala_config` — keyword merged over the base config (use `:omit` as a
      value to drop a key)
    * `:dala_exs` — raw `dala.exs` contents (overrides config generation)
    * `:android` / `:ios` — create the platform scaffold (default true)
    * `:gradlew` — `:executable` (default), `:nonexec`, or `:missing`
    * `:otp_caches` — list of `:android`, `:android_arm32`, `:ios_sim`, `:ios_device`
      (default `[:android, :ios_sim]`)
    * `:tool_versions` — contents for `.tool-versions`
    * `:deps` — override dependency setup (`:healthy` default)
  """
  def make_healthy_project(tmp, opts \\ []) do
    File.write!(
      Path.join(tmp, "mix.exs"),
      "defmodule X.MixProject do\n  def project, do: [app: :x]\nend\n"
    )

    if Keyword.get(opts, :deps, :healthy) == :healthy do
      File.write!(Path.join(tmp, "mix.lock"), "")
      File.mkdir_p!(Path.join(tmp, "deps/foo"))
    end

    File.mkdir_p!(Path.join(tmp, "_build/dev/lib/app/ebin"))
    File.write!(Path.join(tmp, "_build/dev/lib/app/ebin/foo.beam"), "beam")

    if Keyword.get(opts, :android, true) do
      File.mkdir_p!(Path.join(tmp, "android"))

      File.write!(
        Path.join(tmp, "android/local.properties"),
        "sdk.dir=#{Path.join(tmp, "sdk")}\n"
      )

      gradlew = Path.join(tmp, "android/gradlew")

      case Keyword.get(opts, :gradlew, :executable) do
        :executable ->
          File.write!(gradlew, "#!/bin/sh\n")
          File.chmod!(gradlew, 0o755)

        :nonexec ->
          File.write!(gradlew, "#!/bin/sh\n")
          File.chmod!(gradlew, 0o644)

        :missing ->
          :ok
      end
    end

    if Keyword.get(opts, :ios, true) do
      File.mkdir_p!(Path.join(tmp, "ios"))
      File.write!(Path.join(tmp, "ios/build.sh"), "#!/bin/sh\n")
    end

    case Keyword.get(opts, :dala_exs) do
      raw when is_binary(raw) ->
        File.write!(Path.join(tmp, "dala.exs"), raw)

      _ ->
        base = [
          dala_dir: tmp,
          elixir_lib: tmp,
          bundle_id: "com.example.app"
        ]

        entries =
          Keyword.merge(base, Keyword.get(opts, :dala_config, []))
          |> Enum.reject(fn {_key, value} -> value == :omit end)

        lines =
          Enum.map_join(entries, ",\n", fn {key, value} ->
            "  #{key}: #{inspect(value)}"
          end)

        File.write!(Path.join(tmp, "dala.exs"), "import Config\nconfig :dala_dev,\n#{lines}\n")
    end

    case Keyword.get(opts, :tool_versions) do
      content when is_binary(content) ->
        File.write!(Path.join(tmp, ".tool-versions"), content)

      _ ->
        :ok
    end

    for cache <- Keyword.get(opts, :otp_caches, [:android, :ios_sim]) do
      write_otp_cache(cache)
    end

    if Keyword.get(opts, :android_rust_libs, true) do
      for target <- ["aarch64-linux-android", "armv7-linux-androideabi"] do
        beam_path =
          Path.join([
            tmp,
            "android",
            "jni",
            "rust",
            "target",
            target,
            "release",
            "libdala_beam.a"
          ])

        File.mkdir_p!(Path.dirname(beam_path))
        File.write!(beam_path, "ok")

        nif_path = Path.join([tmp, "target", target, "release", "libdala_nif.a"])
        File.mkdir_p!(Path.dirname(nif_path))
        File.write!(nif_path, "ok")
      end

      nif_manifest = Path.join([tmp, "native", "dala_nif", "Cargo.toml"])
      File.mkdir_p!(Path.dirname(nif_manifest))
      File.write!(nif_manifest, "[package]\nname = \"dala_nif\"\nversion = \"0.0.0\"\n")
    end

    :ok
  end

  @doc "Writes an OTP cache directory of the given kind."
  def write_otp_cache(kind) do
    dir =
      case kind do
        :android -> DalaDev.OtpDownloader.android_otp_dir()
        :android_arm32 -> DalaDev.OtpDownloader.android_otp_dir("armeabi-v7a")
        :ios_sim -> DalaDev.OtpDownloader.ios_sim_otp_dir()
        :ios_device -> DalaDev.OtpDownloader.ios_device_otp_dir()
      end

    File.mkdir_p!(Path.join(dir, "erts-14.0/bin"))

    if kind in [:android, :android_arm32] do
      bin = Path.join(dir, "erts-14.0/bin")
      File.mkdir_p!(bin)

      for name <- ["erl_child_setup", "epmd", "inet_gethost"] do
        File.write!(Path.join(bin, name), DalaDev.Test.AndroidElfFixtures.aligned_elf64())
      end
    end

    if kind == :ios_device do
      epmd_dir = Path.join(dir, "erts/epmd/src")
      File.mkdir_p!(epmd_dir)

      for file <- ~w[epmd.c epmd_srv.c epmd_cli.c epmd.h epmd_int.h] do
        File.write!(Path.join(epmd_dir, file), "/* #{file} */\n")
      end
    end

    dir
  end

  @doc "Returns true when running on macOS."
  def macos?, do: match?({:unix, :darwin}, :os.type())

  @doc """
  Installs the standard healthy process-dictionary seams.

  Override `sim_json` to customize booted simulator discovery.
  """
  def healthy_mocks(sim_json \\ nil) do
    sim_json =
      sim_json ||
        Jason.encode!(%{
          "devices" => %{
            "com.apple.CoreSimulator.SimRuntime.iOS-18-0" => [
              %{"name" => "iPhone 16", "udid" => "UDID-1", "state" => "Booted"}
            ]
          }
        })

    Process.put(:dala_doctor_find_exe, fn name -> "/usr/bin/#{name}" end)

    Process.put(:dala_doctor_sys_cmd, fn
      "epmd", ["-names"], _opts ->
        {"name app at 127.0.0.1:4369\n", 0}

      "xcodebuild", ["-version"], _opts ->
        {"Xcode 16.0\nBuild version 16A242d\n", 0}

      "/usr/bin/java", ["-version"], _opts ->
        {"openjdk version \"21.0.1\" 2023-10-17\n", 0}

      "adb", ["devices", "-l"], _opts ->
        {"List of devices attached\nS1\tdevice product:x model:Pixel_7\n", 0}

      "xcrun", ["simctl", "list", "devices", "booted", "--json"], _opts ->
        {sim_json, 0}

      "lsof", ["-i", ":4200", "-sTCP:LISTEN"], _opts ->
        {"", 1}

      _cmd, _args, _opts ->
        {"", 1}
    end)

    :ok
  end

  @doc """
  Installs configurable seams.

  `find` is a map or function for executable lookup (default: every tool found
  at `/usr/bin/<name>`). `sys_cmd` is a 3-arity function; unmatched commands
  fall back to `{"", 1}`.
  """
  def install_seams(find \\ nil, sys_cmd \\ nil) do
    finder =
      cond do
        is_function(find, 1) -> find
        is_map(find) -> fn name -> Map.get(find, name, "/usr/bin/#{name}") end
        true -> fn name -> "/usr/bin/#{name}" end
      end

    runner =
      cond do
        is_function(sys_cmd, 3) ->
          sys_cmd

        true ->
          fn _cmd, _args, _opts -> {"", 1} end
      end

    Process.put(:dala_doctor_find_exe, finder)
    Process.put(:dala_doctor_sys_cmd, runner)
    :ok
  end

  @doc """
  Overrides executable lookup on top of the currently installed seam.

  `fun` receives `(name, original_finder)` and returns the resolved path or nil.
  """
  def override_find(fun) when is_function(fun, 2) do
    original = Process.get(:dala_doctor_find_exe) || (&System.find_executable/1)
    Process.put(:dala_doctor_find_exe, fn name -> fun.(name, original) end)
    :ok
  end

  @doc """
  Overrides command execution on top of the currently installed seam.

  `fun` receives `(cmd, args, opts)` and returns `{output, exit_code}` or
  `:passthrough` to delegate to the original runner.
  """
  def override_sys_cmd(fun) when is_function(fun, 3) do
    original = Process.get(:dala_doctor_sys_cmd) || (&System.cmd/3)

    Process.put(:dala_doctor_sys_cmd, fn cmd, args, opts ->
      case fun.(cmd, args, opts) do
        :passthrough -> original.(cmd, args, opts)
        result -> result
      end
    end)

    :ok
  end

  @doc "Finds the first diagnostic with the given id in a report or diagnostic list."
  def find_diagnostic(%DalaDev.Doctor.Report{diagnostics: diagnostics}, id),
    do: find_diagnostic(diagnostics, id)

  def find_diagnostic(diagnostics, id) when is_list(diagnostics) do
    Enum.find(diagnostics, &(&1.id == id))
  end

  @doc "Returns all diagnostics with the given id."
  def find_diagnostics(%DalaDev.Doctor.Report{diagnostics: diagnostics}, id),
    do: find_diagnostics(diagnostics, id)

  def find_diagnostics(diagnostics, id) when is_list(diagnostics) do
    Enum.filter(diagnostics, &(&1.id == id))
  end

  @doc """
  Runs `fun` while capturing stdout and stderr separately and trapping
  `Mix.Error` (and any other exception) as `outcome`.

  Returns `%{stdout: binary, stderr: binary, outcome: {:ok, term} | {:raise, exception} | {:catch, kind, value}}`.
  """
  def capture_run(fun) when is_function(fun, 0) do
    stdout =
      ExUnit.CaptureIO.capture_io(:stdio, fn ->
        stderr =
          ExUnit.CaptureIO.capture_io(:stderr, fn ->
            outcome =
              try do
                {:ok, fun.()}
              rescue
                e -> {:raise, e}
              catch
                kind, value -> {:catch, kind, value}
              end

            send(self(), {:capture_outcome, outcome})
          end)

        send(self(), {:capture_stderr, stderr})
      end)

    stderr =
      receive do
        {:capture_stderr, value} -> value
      end

    outcome =
      receive do
        {:capture_outcome, value} -> value
      end

    %{stdout: stdout, stderr: stderr, outcome: outcome}
  end

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)
end
