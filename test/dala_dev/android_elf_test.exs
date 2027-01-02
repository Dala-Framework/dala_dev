defmodule DalaDev.AndroidElfTest do
  use ExUnit.Case, async: true

  alias DalaDev.AndroidElf

  describe "check_file/2" do
    test "accepts an ELF64 with 16KB-aligned PT_LOAD" do
      path = tmp_path("aligned64.so")
      File.write!(path, elf64(pt_load_align: 0x4000))

      assert {:ok, check} = AndroidElf.check_file(path)
      assert check.ok?
      assert check.aligns == [0x4000]
      assert check.error == nil
    end

    test "rejects an ELF64 with 4KB-aligned PT_LOAD" do
      path = tmp_path("misaligned64.so")
      File.write!(path, elf64(pt_load_align: 0x1000))

      assert {:ok, check} = AndroidElf.check_file(path)
      refute check.ok?
      assert check.aligns == [0x1000]
    end

    test "accepts an ELF32 with 16KB-aligned PT_LOAD" do
      path = tmp_path("aligned32.so")
      File.write!(path, elf32(pt_load_align: 0x4000))

      assert {:ok, check} = AndroidElf.check_file(path)
      assert check.ok?
      assert check.aligns == [0x4000]
    end

    test "rejects an ELF32 with 4KB-aligned PT_LOAD" do
      path = tmp_path("misaligned32.so")
      File.write!(path, elf32(pt_load_align: 0x1000))

      assert {:ok, check} = AndroidElf.check_file(path)
      refute check.ok?
      assert check.aligns == [0x1000]
    end

    test "rejects a non-ELF file" do
      path = tmp_path("not-elf.txt")
      File.write!(path, "hello")

      assert {:error, :not_elf} = AndroidElf.check_file(path)
    end

    test "returns enoent for missing file" do
      assert {:error, :enoent} = AndroidElf.check_file(tmp_path("missing.so"))
    end
  end

  describe "check_otp_runtime/2" do
    test "accepts runtime when all required ERTS helpers are 16KB-aligned" do
      dir = tmp_dir("otp-ok")
      bin = Path.join([dir, "erts-16.1", "bin"])
      File.mkdir_p!(bin)

      for name <- AndroidElf.erts_helpers(),
          do: File.write!(Path.join(bin, name), elf64(pt_load_align: 0x4000))

      result = AndroidElf.check_otp_runtime(dir)
      assert result.ok?
      assert result.missing == []
      assert length(result.checks) == 3
      assert Enum.all?(result.checks, & &1.ok?)
    end

    test "rejects runtime when one helper is misaligned" do
      dir = tmp_dir("otp-bad")
      bin = Path.join([dir, "erts-16.1", "bin"])
      File.mkdir_p!(bin)
      File.write!(Path.join(bin, "erl_child_setup"), elf64(pt_load_align: 0x4000))
      File.write!(Path.join(bin, "epmd"), elf64(pt_load_align: 0x1000))
      File.write!(Path.join(bin, "inet_gethost"), elf64(pt_load_align: 0x4000))

      result = AndroidElf.check_otp_runtime(dir)
      refute result.ok?
      assert result.missing == []
      bad = Enum.reject(result.checks, & &1.ok?)
      assert length(bad) == 1
      assert Path.basename(hd(bad).path) == "epmd"
      assert hd(bad).aligns == [0x1000]
    end

    test "rejects runtime when required helpers are missing" do
      dir = tmp_dir("otp-missing")
      File.mkdir_p!(Path.join([dir, "erts-16.1", "bin"]))

      result = AndroidElf.check_otp_runtime(dir)
      refute result.ok?
      assert Enum.sort(result.missing) == Enum.sort(AndroidElf.erts_helpers())
      assert result.checks == []
    end
  end

  describe "android_otp_16kb_issue/2" do
    test "returns nil for aligned runtime" do
      dir = tmp_dir("otp-issue-ok")
      bin = Path.join([dir, "erts-16.1", "bin"])
      File.mkdir_p!(bin)

      for name <- AndroidElf.erts_helpers(),
          do: File.write!(Path.join(bin, name), elf64(pt_load_align: 0x4000))

      assert AndroidElf.android_otp_16kb_issue(dir, target: "android-arm64") == nil
    end

    test "returns actionable message for misaligned runtime" do
      dir = tmp_dir("otp-issue-bad")
      bin = Path.join([dir, "erts-16.1", "bin"])
      File.mkdir_p!(bin)
      File.write!(Path.join(bin, "erl_child_setup"), elf64(pt_load_align: 0x1000))
      File.write!(Path.join(bin, "epmd"), elf64(pt_load_align: 0x4000))
      File.write!(Path.join(bin, "inet_gethost"), elf64(pt_load_align: 0x4000))

      msg = AndroidElf.android_otp_16kb_issue(dir, target: "android-arm64")
      assert msg =~ "not 16 KB ELF-aligned"
      assert msg =~ "erl_child_setup"
      assert msg =~ "0x1000"
      assert msg =~ "mix dala.otp clear --target android-arm64"
      assert msg =~ "mix dala.otp build --target android-arm64"
    end
  end

  defp tmp_dir(prefix) do
    path =
      Path.join(System.tmp_dir!(), "dala_elf_#{prefix}_#{System.unique_integer([:positive])}")

    File.mkdir_p!(path)
    on_exit_make = fn -> File.rm_rf(path) end
    ExUnit.Callbacks.on_exit(on_exit_make)
    path
  end

  defp tmp_path(name) do
    dir = tmp_dir("file")
    Path.join(dir, name)
  end

  # Minimal ELF64 little-endian with one PT_LOAD program header.
  defp elf64(opts) do
    p_align = Keyword.fetch!(opts, :pt_load_align)
    phoff = 64
    phentsize = 56
    phnum = 1
    ehsize = 64

    ident =
      <<0x7F, ?E, ?L, ?F, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0>>

    header =
      <<2::16-little, 183::16-little, 1::32-little, 0::64-little, phoff::64-little, 0::64-little,
        0::32-little, ehsize::16-little, phentsize::16-little, phnum::16-little, 0::16-little,
        0::16-little, 0::16-little>>

    # PT_LOAD = 1, flags=5, offset/vaddr/paddr/filesz/memsz arbitrary, p_align as requested
    phdr =
      <<1::32-little, 5::32-little, 0::64-little, 0::64-little, 0::64-little, 0::64-little,
        0::64-little, p_align::64-little>>

    ident <> header <> phdr
  end

  # Minimal ELF32 little-endian with one PT_LOAD program header.
  defp elf32(opts) do
    p_align = Keyword.fetch!(opts, :pt_load_align)
    phoff = 52
    phentsize = 32
    phnum = 1
    ehsize = 52

    ident = <<0x7F, ?E, ?L, ?F, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0>>

    header =
      <<2::16-little, 40::16-little, 1::32-little, 0::32-little, phoff::32-little, 0::32-little,
        0::32-little, ehsize::16-little, phentsize::16-little, phnum::16-little, 0::16-little,
        0::16-little, 0::16-little>>

    phdr =
      <<1::32-little, 0::32-little, 0::32-little, 0::32-little, 0::32-little, 0::32-little,
        5::32-little, p_align::32-little>>

    ident <> header <> phdr
  end

  describe "scan_paths/2 attribution" do
    test "attributes OTP helpers, Dala Rust libs, and third-party libs" do
      dir = tmp_dir("scan")
      otp = Path.join(dir, "liberl_child_setup.so")
      dala = Path.join(dir, "libdala_nif.so")
      vendor = Path.join(dir, "libbarhopper_v3.so")
      File.write!(otp, elf64(pt_load_align: 0x1000))
      File.write!(dala, elf64(pt_load_align: 0x4000))
      File.write!(vendor, elf64(pt_load_align: 0x1000))

      results = AndroidElf.scan_paths([otp, dala, vendor])
      by_name = Map.new(results, fn r -> {Path.basename(r.path), r} end)

      refute by_name["liberl_child_setup.so"].ok?
      assert by_name["liberl_child_setup.so"].source == :otp_runtime
      assert by_name["liberl_child_setup.so"].remediation =~ "mix dala.otp"

      assert by_name["libdala_nif.so"].ok?
      assert by_name["libdala_nif.so"].source == :dala_rust

      refute by_name["libbarhopper_v3.so"].ok?
      assert by_name["libbarhopper_v3.so"].source == :app_or_third_party
      assert by_name["libbarhopper_v3.so"].remediation =~ "16 KB ELF linker flags"
      assert by_name["libbarhopper_v3.so"].remediation =~ "CameraX/ML Kit"

      diags = AndroidElf.format_scan_diagnostics(results)

      assert Enum.any?(
               diags,
               &(&1 =~ "liberl_child_setup.so" and &1 =~ "OTP runtime" and &1 =~ "0x1000")
             )

      assert Enum.any?(diags, &(&1 =~ "libbarhopper_v3.so" and &1 =~ "app/third-party"))
    end
  end
end
