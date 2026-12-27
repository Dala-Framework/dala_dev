defmodule DalaDev.Deploy.BeamsTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Beams

  describe "count_beams/1" do
    test "counts .beam files across directories" do
      dir = Path.join(System.tmp_dir!(), "dala_beams_test_#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)

      on_exit(fn -> File.rm_rf(dir) end)

      File.write!(Path.join(dir, "a.beam"), "")
      File.write!(Path.join(dir, "b.beam"), "")
      File.write!(Path.join(dir, "not_beam.txt"), "")

      assert Beams.count_beams([dir]) == 2
    end

    test "returns 0 for missing or empty dirs" do
      missing = Path.join(System.tmp_dir!(), "nope_#{System.unique_integer([:positive])}")
      empty = Path.join(System.tmp_dir!(), "empty_#{System.unique_integer([:positive])}")
      File.mkdir_p!(empty)
      on_exit(fn -> File.rm_rf(empty) end)

      assert Beams.count_beams([missing, empty]) == 0
    end
  end

  describe "generate_crypto_shim/0" do
    test "generates a compiled crypto shim with beam and app file" do
      assert {:ok, dir} = Beams.generate_crypto_shim()
      assert File.dir?(dir)
      assert File.exists?(Path.join(dir, "crypto.beam"))
      assert File.exists?(Path.join(dir, "crypto.app"))

      app = File.read!(Path.join(dir, "crypto.app"))
      assert app =~ "application,crypto"
      assert app =~ "crypto"
    end
  end

  describe "collect_beam_dirs/0" do
    test "returns existing directories including a compiled runtime ebin" do
      dirs = Beams.collect_beam_dirs()

      assert is_list(dirs)
      assert dirs != []
      assert Enum.all?(dirs, &File.dir?/1)
      assert Enum.any?(dirs, &String.ends_with?(&1, "/ebin"))
    end
  end
end
