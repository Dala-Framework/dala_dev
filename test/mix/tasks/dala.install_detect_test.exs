defmodule Mix.Tasks.Dala.InstallDetectTest do
  use ExUnit.Case, async: false

  describe "detect_android_sdk/0" do
    test "returns a path string or nil without crashing" do
      result = Mix.Tasks.Dala.Install.detect_android_sdk()
      assert is_binary(result) or is_nil(result)
    end

    test "prefers ANDROID_HOME when set to a real dir" do
      dir = Path.join("test_tmp", "fake_android_sdk_#{System.unique_integer()}")
      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)

      System.put_env("ANDROID_HOME", Path.absname(dir))
      on_exit(fn -> System.delete_env("ANDROID_HOME") end)

      assert Mix.Tasks.Dala.Install.detect_android_sdk() == Path.absname(dir)
    end

    test "skips ANDROID_HOME set to a nonexistent dir" do
      previous = System.get_env("ANDROID_HOME")
      System.put_env("ANDROID_HOME", "/definitely/not/a/real/sdk")

      on_exit(fn ->
        if previous,
          do: System.put_env("ANDROID_HOME", previous),
          else: System.delete_env("ANDROID_HOME")
      end)

      result = Mix.Tasks.Dala.Install.detect_android_sdk()
      refute result == "/definitely/not/a/real/sdk"
    end
  end


  describe "has_active_sdk_dir?/1" do
    test "true for active sdk.dir" do
      assert Mix.Tasks.Dala.Install.has_active_sdk_dir?("sdk.dir=/opt/sdk\n")
    end

    test "false for commented placeholder" do
      refute Mix.Tasks.Dala.Install.has_active_sdk_dir?("# sdk.dir=/opt/sdk\n")
    end

    test "false for empty content" do
      refute Mix.Tasks.Dala.Install.has_active_sdk_dir?("")
    end
  end

  describe "ensure_sdk_dir/2" do
    test "nil path is a no-op" do
      assert Mix.Tasks.Dala.Install.ensure_sdk_dir("a=1\n", nil) == "a=1\n"
    end

    test "replaces active sdk.dir" do
      out = Mix.Tasks.Dala.Install.ensure_sdk_dir("sdk.dir=/old\nother=1\n", "/new")
      assert out =~ "sdk.dir=/new"
      refute out =~ "/old"
      assert out =~ "other=1"
    end

    test "replaces commented placeholder" do
      out = Mix.Tasks.Dala.Install.ensure_sdk_dir("# sdk.dir=/old\nother=1\n", "/new")
      assert out =~ "sdk.dir=/new"
      refute out =~ "# sdk.dir"
    end

    test "prepends line when neither exists" do
      out = Mix.Tasks.Dala.Install.ensure_sdk_dir("other=1\n", "/new")
      assert out == "sdk.dir=/new\nother=1\n"
    end
  end

  describe "replace_prop/3" do
    test "replaces matching key line" do
      assert Mix.Tasks.Dala.Install.replace_prop("dala_dir=/old\n", "dala_dir", "/new") ==
               "dala_dir=/new\n"
    end

    test "nil value is a no-op" do
      assert Mix.Tasks.Dala.Install.replace_prop("dala_dir=/old\n", "dala_dir", nil) ==
               "dala_dir=/old\n"
    end
  end

  describe "write_local_properties/2" do
    test "updates placeholder paths in local.properties" do
      dir = Path.join(System.tmp_dir!(), "dala_props_#{System.unique_integer([:positive])}")
      File.mkdir_p!(Path.join(dir, "android"))

      File.write!(
        Path.join(dir, "android/local.properties"),
        "sdk.dir=/existing/sdk\ndala.dala_dir=/path/to/dala\ndala.otp_release=/path/to/otp\n"
      )

      on_exit(fn -> File.rm_rf!(dir) end)

      Mix.Tasks.Dala.Install.write_local_properties(dir, dala_dir: "/my/dala")

      content = File.read!(Path.join(dir, "android/local.properties"))
      assert content =~ "dala.dala_dir=/my/dala"
      refute content =~ "/path/to/"
    end

    test "does not touch file when nothing is needed" do
      dir = Path.join(System.tmp_dir!(), "dala_props2_#{System.unique_integer([:positive])}")
      File.mkdir_p!(Path.join(dir, "android"))
      original = "sdk.dir=/existing/sdk\ndala.dala_dir=/my/dala\n"
      File.write!(Path.join(dir, "android/local.properties"), original)
      on_exit(fn -> File.rm_rf!(dir) end)

      Mix.Tasks.Dala.Install.write_local_properties(dir, dala_dir: "/my/dala")
      assert File.read!(Path.join(dir, "android/local.properties")) == original
    end
  end
end
