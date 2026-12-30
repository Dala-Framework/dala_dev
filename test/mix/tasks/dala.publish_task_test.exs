defmodule Mix.Tasks.Dala.PublishTaskTest do
  use ExUnit.Case, async: false

  setup do
    prev = Application.get_env(:dala_dev, :publish_task_hooks)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala_dev, :publish_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :publish_task_hooks)
    end)

    :ok
  end

  test "run/1 raises on non-macos" do
    Application.put_env(:dala_dev, :publish_task_hooks, %{os_type: fn -> {:unix, :linux} end})
    assert_raise Mix.Error, ~r/only supported on macOS/, fn -> Mix.Tasks.Dala.Publish.run([]) end
  end

  test "run/1 raises when xcrun is missing" do
    Application.put_env(:dala_dev, :publish_task_hooks, %{
      os_type: fn -> {:unix, :darwin} end,
      find_executable: fn _ -> nil end
    })

    assert_raise Mix.Error, ~r/xcrun not found/, fn -> Mix.Tasks.Dala.Publish.run([]) end
  end

  test "run/1 raises when ipa path does not exist" do
    Application.put_env(:dala_dev, :publish_task_hooks, %{
      os_type: fn -> {:unix, :darwin} end,
      find_executable: fn _ -> "/usr/bin/xcrun" end
    })

    assert_raise Mix.Error, ~r/IPA not found/, fn ->
      Mix.Tasks.Dala.Publish.run(["/tmp/nope.ipa"])
    end
  end

  describe "full publish path" do
    import ExUnit.CaptureIO

    setup do
      cwd = File.cwd!()
      dir = Path.join(System.tmp_dir!(), "dala_publish_#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)

      on_exit(fn ->
        File.cd!(cwd)
        File.rm_rf!(dir)
      end)

      %{dir: dir}
    end

    defp base_hooks(parent) do
      %{
        os_type: fn -> {:unix, :darwin} end,
        find_executable: fn _ -> "/usr/bin/xcrun" end,
        install_p8: fn key_path, key_id -> send(parent, {:install, key_path, key_id}) end,
        cmd: fn cmd, args, opts ->
          send(parent, {:cmd, cmd, args, opts})
          {"", 0}
        end
      }
    end

    test "uploads ipa with verbose flag", %{dir: dir} do
      File.write!(Path.join(dir, "dala.exs"), """
      import Config
      config :dala_dev, app_store_connect: [key_id: "KID", issuer_id: "ISS", key_path: "key.p8"]
      """)

      File.write!(Path.join(dir, "key.p8"), "key")
      ipa = Path.join(dir, "App.ipa")
      File.write!(ipa, "ipa")
      File.cd!(dir)

      Application.put_env(:dala_dev, :publish_task_hooks, base_hooks(self()))
      out = capture_io(fn -> Mix.Tasks.Dala.Publish.run([ipa, "--verbose"]) end)
      assert out =~ "Upload accepted"

      assert_receive {:install, key_path, "KID"}
      assert key_path == Path.expand("key.p8")
      assert_receive {:cmd, "xcrun", args, _opts}
      assert "--upload-app" in args
      assert "--verbose" in args
      assert ipa in args
    end

    test "altool failure raises", %{dir: dir} do
      File.write!(Path.join(dir, "dala.exs"), """
      import Config
      config :dala_dev, app_store_connect: [key_id: "KID", issuer_id: "ISS", key_path: "key.p8"]
      """)

      File.write!(Path.join(dir, "key.p8"), "key")
      ipa = Path.join(dir, "App.ipa")
      File.write!(ipa, "ipa")
      File.cd!(dir)

      hooks = Map.put(base_hooks(self()), :cmd, fn _cmd, _args, _opts -> {"err", 1} end)
      Application.put_env(:dala_dev, :publish_task_hooks, hooks)

      assert_raise Mix.Error, ~r/altool exited 1/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([ipa]) end)
      end
    end
  end

  describe "ipa resolution and config validation" do
    import ExUnit.CaptureIO

    setup do
      cwd = File.cwd!()
      dir = Path.join(System.tmp_dir!(), "dala_publish_cfg_#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)

      on_exit(fn ->
        File.cd!(cwd)
        File.rm_rf!(dir)
      end)

      Application.put_env(:dala_dev, :publish_task_hooks, %{
        os_type: fn -> {:unix, :darwin} end,
        find_executable: fn _ -> "/usr/bin/xcrun" end
      })

      File.cd!(dir)
      %{dir: dir}
    end

    test "missing dala.exs raises" do
      ipa = Path.join(File.cwd!(), "App.ipa")
      File.write!(ipa, "ipa")

      assert_raise Mix.Error, ~r/dala.exs not found/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([ipa]) end)
      end
    end

    test "missing app_store_connect raises", %{dir: dir} do
      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, dala_dir: \"/x\"\n"
      )

      ipa = Path.join(dir, "App.ipa")
      File.write!(ipa, "ipa")

      assert_raise Mix.Error, ~r/Missing :app_store_connect/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([ipa]) end)
      end
    end

    test "missing key_id raises", %{dir: dir} do
      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, app_store_connect: [issuer_id: \"I\", key_path: \"k\"]\n"
      )

      ipa = Path.join(dir, "App.ipa")
      File.write!(ipa, "ipa")

      assert_raise Mix.Error, ~r/key_id/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([ipa]) end)
      end
    end

    test "no ipa found raises and auto-discovers single ipa", %{dir: dir} do
      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, app_store_connect: [key_id: \"K\", issuer_id: \"I\", key_path: \"k\"]\n"
      )

      assert_raise Mix.Error, ~r/No .ipa found/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([]) end)
      end

      rel_dir = Path.join(dir, "_build/dala_release")
      File.mkdir_p!(rel_dir)
      File.write!(Path.join(rel_dir, "App.ipa"), "ipa")
      File.write!(Path.join(dir, "k"), "key")

      hooks = %{
        os_type: fn -> {:unix, :darwin} end,
        find_executable: fn _ -> "xcrun" end,
        install_p8: fn _, _ -> :ok end,
        cmd: fn _cmd, _args, _opts -> {"", 0} end
      }

      Application.put_env(:dala_dev, :publish_task_hooks, hooks)
      out = capture_io(fn -> Mix.Tasks.Dala.Publish.run([]) end)
      assert out =~ "Upload accepted"

      File.write!(Path.join(rel_dir, "Other.ipa"), "ipa")

      assert_raise Mix.Error, ~r/Multiple .ipas/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run([]) end)
      end
    end

    test "too many args raises usage" do
      assert_raise Mix.Error, ~r/Usage: mix dala.publish/, fn ->
        capture_io(fn -> Mix.Tasks.Dala.Publish.run(["a.ipa", "b.ipa"]) end)
      end
    end
  end
end
