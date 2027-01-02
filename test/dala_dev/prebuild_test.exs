defmodule DalaDev.PrebuildTest do
  use ExUnit.Case, async: true

  alias DalaDev.Prebuild

  test "reports android rust artifacts as up to date when nothing is missing" do
    project_dir = tmp_project!(android?: true)
    dala_dir = fake_dala_with_android_libs!(project_dir, ["arm64-v8a"])

    ensure = fn ^dala_dir, _opts -> :ok end

    assert {:ok, report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: dala_dir,
               android_abis: ["arm64-v8a"],
               android_ensure: ensure
             )

    assert report.status == :noop

    assert [
             %{platform: :android, kind: :android_rust_beam, status: :ok},
             %{platform: :android, kind: :android_rust_nif, status: :ok}
           ] = report.items
  end

  test "reports built when missing android rust artifacts were prebuilt" do
    project_dir = tmp_project!(android?: true)

    ensure = fn dala_dir, opts ->
      assert dala_dir == project_dir
      assert opts[:abis] == ["arm64-v8a"]
      assert opts[:artifact] in [:beam, :nif]
      :ok
    end

    # Force missing_before by pointing to a dala_dir without libs and using custom ensure.
    assert {:ok, report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: project_dir,
               android_abis: ["arm64-v8a"],
               android_ensure: ensure
             )

    assert report.status == :ok

    assert [
             %{status: :built, message: "Built missing Android Rust beam libraries"},
             %{status: :built, message: "Built missing Android Rust nif libraries"}
           ] = report.items
  end

  test "returns actionable error when prebuild cannot build missing artifact" do
    project_dir = tmp_project!(android?: true)

    ensure = fn _dala_dir, opts ->
      if opts[:artifact] == :beam do
        {:error,
         %{
           kind: :missing_ndk,
           message: "Android NDK is missing; cannot build missing Dala Android Rust library",
           remediation: ["Install Android NDK"],
           path: "/fake/libdala_beam.a"
         }}
      else
        :ok
      end
    end

    assert {:error, report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: project_dir,
               android_abis: ["arm64-v8a"],
               android_ensure: ensure
             )

    assert report.status == :error
    assert [item] = report.errors
    assert item.kind == :android_rust_beam
    assert item.message =~ "NDK"
    assert item.remediation == ["Install Android NDK"]
    assert Prebuild.prerequisite_issue?(item)
  end

  test "skips android prebuild when project has no android dir" do
    project_dir = tmp_project!(android?: false)

    assert {:ok, report} = Prebuild.run(project_dir: project_dir, platforms: [:android])
    assert [%{status: :skipped, platform: :android}] = report.items
  end

  test "loads dala_dir from dala.exs when not passed explicitly" do
    project_dir = tmp_project!(android?: true)
    dala_dir = fake_dala_with_android_libs!(project_dir, ["arm64-v8a"])

    File.write!(Path.join(project_dir, "dala.exs"), """
    import Config
    config :dala_dev, dala_dir: #{inspect(dala_dir)}
    """)

    ensure = fn got_dir, _opts ->
      assert got_dir == dala_dir
      :ok
    end

    assert {:ok, report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               android_abis: ["arm64-v8a"],
               android_ensure: ensure
             )

    assert report.status == :noop
  end

  test "target android-emulator selects emulator ABI only (default device ABI preserved otherwise)" do
    project_dir = tmp_project!(android?: true)

    ensure = fn _dala_dir, opts ->
      assert opts[:abis] == ["x86_64"]
      :ok
    end

    assert {:ok, _report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: project_dir,
               target: "android-emulator",
               android_devices: [],
               host_arch: "x86_64",
               android_ensure: ensure
             )
  end

  test "explicit --abis override wins over target" do
    project_dir = tmp_project!(android?: true)

    ensure = fn _dala_dir, opts ->
      assert opts[:abis] == ["arm64-v8a"]
      :ok
    end

    assert {:ok, _report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: project_dir,
               target: "android-emulator",
               android_abis: ["arm64-v8a"],
               android_devices: [],
               host_arch: "x86_64",
               android_ensure: ensure
             )
  end

  test "invalid target fails actionably" do
    project_dir = tmp_project!(android?: true)

    assert {:error, report} =
             Prebuild.run(
               project_dir: project_dir,
               platforms: [:android],
               dala_dir: project_dir,
               target: "android-potato",
               android_devices: [],
               host_arch: "x86_64"
             )

    assert [item] = report.errors
    assert item.message =~ "unknown --target"
    assert item.message =~ "android-potato"
  end

  defp tmp_project!(opts) do
    dir = Path.join(System.tmp_dir!(), "dala_prebuild_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    if opts[:android?], do: File.mkdir_p!(Path.join(dir, "android"))
    dir
  end

  defp fake_dala_with_android_libs!(base_dir, abis) do
    dala_dir = Path.join(base_dir, "deps/dala")

    targets = %{
      "arm64-v8a" => "aarch64-linux-android",
      "armeabi-v7a" => "armv7-linux-androideabi",
      "x86_64" => "x86_64-linux-android",
      "x86" => "i686-linux-android"
    }

    Enum.each(abis, fn abi ->
      target = Map.fetch!(targets, abi)
      # Both artifacts are produced into CARGO_TARGET_DIR=<dala_dir>/target by AndroidRust.
      out_dir = Path.join([dala_dir, "target", target, "release"])
      File.mkdir_p!(out_dir)
      File.write!(Path.join(out_dir, "libdala_beam.a"), "fake")
      File.write!(Path.join(out_dir, "libdala_nif.a"), "fake")
    end)

    dala_dir
  end
end
