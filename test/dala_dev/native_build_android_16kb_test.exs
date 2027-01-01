defmodule DalaDev.NativeBuildAndroid16kbTest do
  use ExUnit.Case, async: true

  alias DalaDev.NativeBuild

  test "ensure_jni_libs copies aligned ERTS helpers into jniLibs" do
    root = tmp_dir()
    otp_dir = Path.join(root, "otp")
    project_dir = Path.join(root, "project")
    File.mkdir_p!(project_dir)
    DalaDev.Test.AndroidElfFixtures.write_android_runtime!(otp_dir, 0x4000)

    assert :ok = NativeBuild.ensure_jni_libs(otp_dir, "arm64-v8a", project_dir)

    jni = Path.join([project_dir, "android", "app", "src", "main", "jniLibs", "arm64-v8a"])
    assert File.exists?(Path.join(jni, "liberl_child_setup.so"))
    assert File.exists?(Path.join(jni, "libepmd.so"))
    assert File.exists?(Path.join(jni, "libinet_gethost.so"))
  end

  test "ensure_jni_libs rejects misaligned ERTS helpers with actionable diagnostic" do
    root = tmp_dir()
    otp_dir = Path.join(root, "otp")
    project_dir = Path.join(root, "project")
    File.mkdir_p!(project_dir)
    DalaDev.Test.AndroidElfFixtures.write_android_runtime!(otp_dir, 0x1000)

    assert {:error, reason} = NativeBuild.ensure_jni_libs(otp_dir, "arm64-v8a", project_dir)
    assert reason =~ "16 KB ELF-aligned"
    assert reason =~ "erl_child_setup"
    assert reason =~ "android-arm64"
    assert reason =~ "mix dala.otp"

    jni = Path.join([project_dir, "android", "app", "src", "main", "jniLibs", "arm64-v8a"])
    refute File.exists?(Path.join(jni, "liberl_child_setup.so"))
  end

  defp tmp_dir do
    path = Path.join(System.tmp_dir!(), "dala_jni16k_#{System.unique_integer([:positive])}")
    File.mkdir_p!(path)
    on_exit(fn -> File.rm_rf(path) end)
    path
  end
end
