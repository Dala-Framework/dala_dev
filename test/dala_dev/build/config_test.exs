defmodule DalaDev.Build.ConfigTest do
  use ExUnit.Case, async: true

  alias DalaDev.Build.Config

  test "detect_elixir_lib/0 returns an existing lib dir" do
    path = Config.detect_elixir_lib()
    assert is_binary(path)
    assert String.ends_with?(path, "/lib") or File.dir?(path)
  end

  test "resolve_elixir_lib/1 returns configured path when it exists" do
    path = System.tmp_dir!()
    assert Config.resolve_elixir_lib(path) == path
  end

  test "resolve_elixir_lib/1 falls back when configured path is missing" do
    missing = "/tmp/definitely-missing-dala-elixir-lib"
    assert Config.resolve_elixir_lib(missing) == Config.detect_elixir_lib()
  end

  test "resolve_elixir_lib/1 falls back for non-binary" do
    assert Config.resolve_elixir_lib(nil) == Config.detect_elixir_lib()
  end

  test "read_sdk_dir/1 reads and expands sdk.dir from local.properties" do
    dir = Path.join(System.tmp_dir!(), "dala_build_cfg_#{System.unique_integer([:positive])}")
    android = Path.join(dir, "android")
    File.mkdir_p!(android)
    File.write!(Path.join(android, "local.properties"), "sdk.dir=/tmp/my-sdk\n")

    assert {:ok, "/tmp/my-sdk"} = Config.read_sdk_dir(dir)
  end

  test "read_sdk_dir/1 returns error when missing" do
    dir =
      Path.join(System.tmp_dir!(), "dala_build_cfg_missing_#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)
    assert :error = Config.read_sdk_dir(dir)
  end

  test "load_config/1 reads dala.exs and normalizes keys" do
    dir =
      Path.join(System.tmp_dir!(), "dala_build_cfg_load_#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)

    File.write!(Path.join(dir, "dala.exs"), """
    import Config
    config :dala_dev,
      bundle_id: "com.example.test",
      elixir_lib: "#{System.tmp_dir!()}"
    """)

    cfg = Config.load_config(dir)
    assert cfg[:bundle_id] == "com.example.test"
    assert cfg[:elixir_lib] == System.tmp_dir!()
  end

  test "load_config/1 raises when dala.exs is missing" do
    dir =
      Path.join(System.tmp_dir!(), "dala_build_cfg_none_#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)

    assert_raise Mix.Error, ~r/dala.exs not found/, fn ->
      Config.load_config(dir)
    end
  end
end
