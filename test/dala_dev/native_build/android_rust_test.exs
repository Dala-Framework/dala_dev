defmodule DalaDev.NativeBuild.AndroidRustTest do
  use ExUnit.Case, async: true

  alias DalaDev.NativeBuild.AndroidRust

  test "maps supported Android ABIs to Rust targets" do
    assert AndroidRust.abi_to_rust_target("arm64-v8a") == "aarch64-linux-android"
    assert AndroidRust.abi_to_rust_target("armeabi-v7a") == "armv7-linux-androideabi"
    assert AndroidRust.abi_to_rust_target("x86_64") == "x86_64-linux-android"
    assert AndroidRust.abi_to_rust_target("x86") == "i686-linux-android"
    assert AndroidRust.abi_to_rust_target("mips") == nil
  end

  test "resolves expected lib path under dala_dir" do
    dala_dir = "/tmp/dala"
    path = AndroidRust.lib_path(dala_dir, "arm64-v8a")

    assert path ==
             "/tmp/dala/target/aarch64-linux-android/release/libdala_beam.a"
  end

  test "reports missing and present library status" do
    root = tmp_dir()
    dala_dir = Path.join(root, "deps/dala")
    lib = AndroidRust.lib_path(dala_dir, "arm64-v8a")
    File.mkdir_p!(Path.dirname(lib))
    File.write!(lib, "ok")

    status = AndroidRust.library_status(dala_dir, ["arm64-v8a", "armeabi-v7a"])
    assert [%{abi: "arm64-v8a", present?: true}, %{abi: "armeabi-v7a", present?: false}] = status

    missing = AndroidRust.missing_libraries(dala_dir, ["arm64-v8a", "armeabi-v7a"])
    assert [%{abi: "armeabi-v7a", target: "armv7-linux-androideabi"}] = missing
  end

  test "returns :ok when required libraries are present" do
    dala_dir = make_dala_rust_project(tmp_dir(), ["arm64-v8a"])

    assert :ok == AndroidRust.ensure(dala_dir, abis: ["arm64-v8a"])
  end

  test "fails with actionable error when dala_dir is missing" do
    assert {:error, issue} = AndroidRust.ensure(nil)
    assert issue.kind == :missing_dala_dir
    assert Enum.any?(issue.remediation, &String.contains?(&1, "dala_dir"))
  end

  test "fails when Dala rust source dir is missing" do
    dala_dir = Path.join(tmp_dir(), "deps/dala")
    File.mkdir_p!(dala_dir)

    assert {:error, issue} = AndroidRust.ensure(dala_dir, abis: ["arm64-v8a"])
    assert issue.kind == :missing_source
    assert issue.path =~ "libdala_beam.a"
    assert Enum.any?(issue.remediation, &String.contains?(&1, "build_android.sh"))
  end

  test "fails when cargo is unavailable" do
    dala_dir = make_dala_rust_project(tmp_dir(), [], create_libs: false)

    assert {:error, issue} =
             AndroidRust.ensure(dala_dir,
               abis: ["arm64-v8a"],
               cargo: nil,
               ndk_home: "/fake/ndk",
               rustup: "/usr/bin/true"
             )

    assert issue.kind == :missing_cargo
    assert Enum.any?(issue.remediation, &String.contains?(&1, "rustup.rs"))
  end

  test "fails when rust android target is missing" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)

    exec = fn "rustup", ["target", "list", "--installed"], _opts ->
      {"aarch64-apple-darwin\n", 0}
    end

    assert {:error, issue} =
             AndroidRust.ensure(dala_dir,
               abis: ["arm64-v8a"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: fake_ndk(root),
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert issue.kind == :missing_rust_target
    assert issue.message =~ "aarch64-linux-android"

    assert Enum.any?(
             issue.remediation,
             &String.contains?(&1, "rustup target add aarch64-linux-android")
           )
  end

  test "readiness reports missing library with prebuild remediation when prerequisites are available" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)

    exec = fn "rustup", ["target", "list", "--installed"], _opts ->
      {"aarch64-linux-android\n", 0}
    end

    assert {:error, issue} =
             AndroidRust.readiness(dala_dir,
               abis: ["arm64-v8a"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert issue.kind == :missing_library
    assert issue.message =~ "build prerequisites are available"
    assert Enum.any?(issue.remediation, &String.contains?(&1, "mix dala.prebuild --android"))
  end

  test "builds missing target with cargo and expected env" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)
    linker = ndk_linker(ndk_home, "aarch64-linux-android")

    exec = fn
      "rustup", ["target", "list", "--installed"], _opts ->
        {"aarch64-linux-android\n", 0}

      "/usr/bin/cargo",
      [
        "build",
        "--manifest-path",
        manifest,
        "--target",
        "aarch64-linux-android",
        "--release"
      ],
      opts ->
        # simulate cargo producing the artifact
        lib = AndroidRust.lib_path(dala_dir, "arm64-v8a")
        File.mkdir_p!(Path.dirname(lib))
        File.write!(lib, "built")

        assert manifest == Path.join([AndroidRust.rust_source_dir(dala_dir), "Cargo.toml"])
        assert opts[:cd] == Path.expand(dala_dir)
        env = Map.new(opts[:env])
        assert env["CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"] == linker
        assert env["CARGO_TARGET_DIR"] == Path.join([Path.expand(dala_dir), "target"])
        assert env["RUSTFLAGS"] =~ "-Wl,-z,max-page-size=16384"
        assert env["RUSTFLAGS"] =~ "-Wl,-z,common-page-size=16384"
        {"ok", 0}
    end

    assert :ok ==
             AndroidRust.ensure(dala_dir,
               abis: ["arm64-v8a"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert File.exists?(AndroidRust.lib_path(dala_dir, "arm64-v8a"))
  end

  test "builds armv7 target using the NDK armv7a clang linker prefix" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)
    linker = ndk_linker(ndk_home, "armv7-linux-androideabi")

    exec = fn
      "rustup", ["target", "list", "--installed"], _opts ->
        {"armv7-linux-androideabi\n", 0}

      "/usr/bin/cargo",
      [
        "build",
        "--manifest-path",
        manifest,
        "--target",
        "armv7-linux-androideabi",
        "--release"
      ],
      opts ->
        lib = AndroidRust.lib_path(dala_dir, "armeabi-v7a")
        File.mkdir_p!(Path.dirname(lib))
        File.write!(lib, "built")

        assert manifest == Path.join([AndroidRust.rust_source_dir(dala_dir), "Cargo.toml"])
        assert opts[:cd] == Path.expand(dala_dir)
        env = Map.new(opts[:env])
        # Rust target triple uses armv7-..., but the NDK linker binary is armv7a-...
        assert env["CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER"] == linker
        assert env["CARGO_TARGET_DIR"] == Path.join([Path.expand(dala_dir), "target"])
        assert linker =~ "armv7a-linux-androideabi24-clang"
        {"ok", 0}
    end

    assert :ok ==
             AndroidRust.ensure(dala_dir,
               abis: ["armeabi-v7a"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert File.exists?(AndroidRust.lib_path(dala_dir, "armeabi-v7a"))
  end

  test "returns actionable error when cargo build fails" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)

    exec = fn
      "rustup", ["target", "list", "--installed"], _opts ->
        {"aarch64-linux-android\n", 0}

      "/usr/bin/cargo",
      ["build", "--manifest-path", _manifest, "--target", "aarch64-linux-android", "--release"],
      _opts ->
        {"error: linker `aarch64-linux-android-clang` not found", 101}
    end

    assert {:error, issue} =
             AndroidRust.ensure(dala_dir,
               abis: ["arm64-v8a"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert issue.kind == :rust_build_failed
    assert issue.abi == "arm64-v8a"
    assert issue.target == "aarch64-linux-android"
    assert issue.path =~ "libdala_beam.a"

    assert Enum.any?(
             issue.remediation,
             &String.contains?(&1, "CARGO_TARGET_DIR=target cargo build")
           )

    assert is_binary(issue.log_path)
  end

  test "resolves expected nif lib path under dala_dir" do
    dala_dir = "/tmp/dala"

    assert AndroidRust.lib_path(dala_dir, "arm64-v8a", :nif) ==
             "/tmp/dala/target/aarch64-linux-android/release/libdala_nif.a"
  end

  test "builds missing nif target with cargo using workspace manifest" do
    root = tmp_dir()
    dala_dir = make_dala_nif_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)
    linker = ndk_linker(ndk_home, "aarch64-linux-android")

    exec = fn
      "rustup", ["target", "list", "--installed"], _opts ->
        {"aarch64-linux-android\n", 0}

      "/usr/bin/cargo",
      [
        "build",
        "--manifest-path",
        manifest,
        "--target",
        "aarch64-linux-android",
        "--release",
        "--lib"
      ],
      opts ->
        assert manifest == AndroidRust.nif_manifest_path(dala_dir)
        assert opts[:cd] == Path.expand(dala_dir)
        env = Map.new(opts[:env])
        assert env["CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"] == linker
        assert env["CARGO_TARGET_DIR"] == Path.join([Path.expand(dala_dir), "target"])

        lib = AndroidRust.lib_path(dala_dir, "arm64-v8a", :nif)
        File.mkdir_p!(Path.dirname(lib))
        File.write!(lib, "built")
        {"ok", 0}
    end

    assert :ok ==
             AndroidRust.ensure(dala_dir,
               abis: ["arm64-v8a"],
               artifact: :nif,
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert File.exists?(AndroidRust.lib_path(dala_dir, "arm64-v8a", :nif))
  end

  test "device default ABI set is preserved" do
    assert AndroidRust.required_abis() == ["arm64-v8a", "armeabi-v7a"]
  end

  test "readiness accepts emulator x86_64 ABI and names it in missing-library remediation" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)
    ndk_home = fake_ndk(root)

    exec = fn "rustup", ["target", "list", "--installed"], _opts ->
      {"x86_64-linux-android\n", 0}
    end

    assert {:error, issue} =
             AndroidRust.readiness(dala_dir,
               abis: ["x86_64"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: ndk_home,
               exec: exec,
               log_dir: Path.join(root, "logs")
             )

    assert issue.kind == :missing_library
    assert issue.abi == "x86_64"
    assert issue.target == "x86_64-linux-android"
    assert Enum.any?(issue.remediation, &String.contains?(&1, "x86_64"))
    assert Enum.any?(issue.remediation, &String.contains?(&1, "x86_64-linux-android"))
  end

  test "unsupported ABI returns actionable error" do
    root = tmp_dir()
    dala_dir = make_dala_rust_project(root, [], create_libs: false)

    assert {:error, issue} =
             AndroidRust.ensure(dala_dir,
               abis: ["mips"],
               cargo: "/usr/bin/cargo",
               rustup: "rustup",
               ndk_home: fake_ndk(root)
             )

    assert issue.kind == :unsupported_abi
    assert issue.abi == "mips"
  end

  defp make_dala_rust_project(root, present_abis, opts \\ []) do
    dala_dir = Path.join(root, "deps/dala")
    source_dir = Path.join([dala_dir, "android", "jni", "rust"])
    File.mkdir_p!(source_dir)
    File.write!(Path.join(source_dir, "build_android.sh"), "#!/bin/bash\n")

    if Keyword.get(opts, :create_libs, true) do
      Enum.each(present_abis, fn abi ->
        path = AndroidRust.lib_path(dala_dir, abi)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "prebuilt")
      end)
    end

    dala_dir
  end

  defp make_dala_nif_project(root, present_abis, opts) do
    dala_dir = Path.join(root, "deps/dala")
    manifest = AndroidRust.nif_manifest_path(dala_dir)
    File.mkdir_p!(Path.dirname(manifest))
    File.write!(manifest, "[package]\nname = \"dala_nif\"\n")

    if Keyword.get(opts, :create_libs, true) do
      Enum.each(present_abis, fn abi ->
        path = AndroidRust.lib_path(dala_dir, abi, :nif)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, "prebuilt")
      end)
    end

    dala_dir
  end

  defp fake_ndk(root) do
    ndk_home = Path.join(root, "ndk/27.0.0")
    host = ndk_host()

    # NDK uses armv7a-... prefix for the 32-bit ARM clang tool, which differs
    # from the Rust target triple (armv7-linux-androideabi).
    for prefix <- ["aarch64-linux-android", "armv7a-linux-androideabi"] do
      bin_dir = Path.join([ndk_home, "toolchains", "llvm", "prebuilt", host, "bin"])
      File.mkdir_p!(bin_dir)
      # use versioned linker name like real NDK
      name = "#{prefix}24-clang"
      path = Path.join(bin_dir, name)
      File.write!(path, "")
      File.chmod!(path, 0o755)
    end

    ndk_home
  end

  defp ndk_linker(ndk_home, target) do
    host = ndk_host()

    prefix =
      case target do
        "armv7-linux-androideabi" -> "armv7a-linux-androideabi"
        other -> other
      end

    Path.join([ndk_home, "toolchains", "llvm", "prebuilt", host, "bin", "#{prefix}24-clang"])
  end

  defp ndk_host do
    case :os.type() do
      {:unix, :darwin} -> "darwin-x86_64"
      {:unix, :linux} -> "linux-x86_64"
      _ -> "linux-x86_64"
    end
  end

  defp tmp_dir do
    path = Path.join(System.tmp_dir!(), "dala_android_rust_#{System.unique_integer([:positive])}")
    File.mkdir_p!(path)
    on_exit(fn -> File.rm_rf!(path) end)
    path
  end
end
