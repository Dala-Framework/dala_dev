defmodule DalaDev.Deploy.BeamsTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Beams

  test "count_beams/1 counts .beam files" do
    dir = Path.join(System.tmp_dir!(), "dala_beams_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.beam"), "")
    File.write!(Path.join(dir, "b.beam"), "")
    File.write!(Path.join(dir, "c.txt"), "")

    assert Beams.count_beams([dir, "/nope"]) == 2
  end

  test "generate_crypto_shim/0 creates compilable shim" do
    assert {:ok, dir} = Beams.generate_crypto_shim()
    assert File.exists?(Path.join(dir, "crypto.beam"))
    assert File.exists?(Path.join(dir, "crypto.app"))
  end

  test "collect_beam_dirs/0 returns existing dirs" do
    dirs = Beams.collect_beam_dirs()
    assert is_list(dirs)
    assert Enum.all?(dirs, &File.dir?/1)
  end
end
