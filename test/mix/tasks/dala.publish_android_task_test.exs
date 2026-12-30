defmodule Mix.Tasks.Dala.PublishAndroidTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :publish_android_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :publish_android_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :publish_android_task_hooks)
    end)

    :ok
  end

  test "run/1 uploads with injected hooks" do
    dir = Path.join(System.tmp_dir!(), "dala_pub_android_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "android"))
    aab = Path.join(dir, "app.aab")
    File.write!(aab, "fake")
    File.cd!(dir)
    parent = self()

    Application.put_env(:dala_dev, :publish_android_task_hooks, %{
      load_config: fn ->
        [package_name: "com.example", service_account_json: "sa.json", track: "internal"]
      end,
      validate_service_account: fn "sa.json" -> %{"type" => "service_account"} end,
      upload: fn path, cfg, track, sa, verbose ->
        send(parent, {:upload, path, cfg[:package_name], track, sa["type"], verbose})
        :ok
      end
    })

    capture_io(fn -> Mix.Tasks.Dala.Publish.Android.run([aab]) end)
    assert_receive {:upload, ^aab, "com.example", "internal", "service_account", nil}
  end

  test "run/1 raises when android dir missing" do
    dir = Path.join(System.tmp_dir!(), "dala_pub_android2_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.cd!(dir)

    assert_raise Mix.Error, ~r/No android\/ directory found/, fn ->
      Mix.Tasks.Dala.Publish.Android.run([])
    end
  end

  describe "aab resolution and validation" do
    setup do
      cwd = File.cwd!()

      dir =
        Path.join(System.tmp_dir!(), "dala_pub_android_cfg_#{System.unique_integer([:positive])}")

      File.mkdir_p!(Path.join(dir, "android"))

      on_exit(fn ->
        File.cd!(cwd)
        File.rm_rf!(dir)
      end)

      File.cd!(dir)
      %{dir: dir}
    end

    test "explicit aab missing or wrong extension raises" do
      assert_raise Mix.Error, ~r/AAB not found/, fn ->
        Mix.Tasks.Dala.Publish.Android.run(["/no/such.aab"])
      end

      txt = Path.join(File.cwd!(), "not_aab.txt")
      File.write!(txt, "x")

      assert_raise Mix.Error, ~r/is not an .aab file/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([txt])
      end

      assert_raise Mix.Error, ~r/Usage: mix dala.publish.android/, fn ->
        Mix.Tasks.Dala.Publish.Android.run(["a.aab", "b.aab"])
      end
    end

    test "default aab missing raises" do
      assert_raise Mix.Error, ~r/No .aab found/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([])
      end
    end

    test "config validation errors", %{dir: dir} do
      aab = Path.join(dir, "app.aab")
      File.write!(aab, "x")

      assert_raise Mix.Error, ~r/dala.exs not found/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end

      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, dala_dir: \"/x\"\n"
      )

      assert_raise Mix.Error, ~r/Missing :google_play/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end

      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, google_play: [package_name: \"com.app\"]\n"
      )

      assert_raise Mix.Error, ~r/service_account_json/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end
    end

    test "validate_service_account! errors on missing/invalid/missing fields and succeeds", %{
      dir: dir
    } do
      aab = Path.join(dir, "app.aab")
      File.write!(aab, "x")

      valid_sa =
        "{\"type\":\"service_account\",\"project_id\":\"p\",\"private_key\":\"k\",\"client_email\":\"e\"}"

      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, google_play: [service_account_json: \"missing.json\", package_name: \"com.app\"]\n"
      )

      assert_raise Mix.Error, ~r/Service account JSON not found/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end

      File.write!(Path.join(dir, "sa.json"), "not json")

      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, google_play: [service_account_json: \"sa.json\", package_name: \"com.app\"]\n"
      )

      assert_raise Mix.Error, ~r/Invalid JSON/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end

      File.write!(Path.join(dir, "sa.json"), "{\"type\":\"service_account\"}")

      assert_raise Mix.Error, ~r/missing required fields/, fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab])
      end

      File.write!(Path.join(dir, "sa.json"), valid_sa)
      parent = self()

      Application.put_env(:dala_dev, :publish_android_task_hooks, %{
        upload: fn path, cfg, track, sa, verbose ->
          send(parent, {:upload, path, cfg[:package_name], track, sa["type"], verbose})
          :ok
        end
      })

      File.write!(
        Path.join(dir, "dala.exs"),
        "import Config\nconfig :dala_dev, google_play: [service_account_json: \"sa.json\", package_name: \"com.app\", track: \"beta\"]\n"
      )

      capture_io(fn ->
        Mix.Tasks.Dala.Publish.Android.run([aab, "--track", "production", "--verbose"])
      end)

      assert_receive {:upload, ^aab, "com.app", "production", "service_account", true}
    end
  end
end
