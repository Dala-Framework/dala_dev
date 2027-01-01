defmodule DalaDev.Test.AndroidElfFixtures do
  @moduledoc false

  def aligned_elf64, do: elf64(0x4000)
  def misaligned_elf64, do: elf64(0x1000)
  def aligned_elf32, do: elf32(0x4000)

  def android_erts_helper_files(align \\ 0x4000) do
    for name <- ["erl_child_setup", "epmd", "inet_gethost"] do
      {"erts-16.1/bin/#{name}", elf64(align)}
    end
  end

  def android_runtime_files(align \\ 0x4000) do
    [{"erts-16.1/bin/beam.smp", "ok"} | android_erts_helper_files(align)]
  end

  def write_android_runtime!(dir, align \\ 0x4000) do
    File.mkdir_p!(Path.join(dir, "erts-16.1/bin"))

    Enum.each(android_runtime_files(align), fn {rel, content} ->
      path = Path.join(dir, rel)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
    end)

    dir
  end

  defp elf64(p_align) do
    phoff = 64
    phentsize = 56
    phnum = 1
    ehsize = 64

    ident = <<0x7F, ?E, ?L, ?F, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0>>

    header =
      <<2::16-little, 183::16-little, 1::32-little, 0::64-little, phoff::64-little, 0::64-little,
        0::32-little, ehsize::16-little, phentsize::16-little, phnum::16-little, 0::16-little, 0::16-little,
        0::16-little>>

    phdr =
      <<1::32-little, 5::32-little, 0::64-little, 0::64-little, 0::64-little, 0::64-little, 0::64-little,
        p_align::64-little>>

    ident <> header <> phdr
  end

  defp elf32(p_align) do
    phoff = 52
    phentsize = 32
    phnum = 1
    ehsize = 52

    ident = <<0x7F, ?E, ?L, ?F, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0>>

    header =
      <<2::16-little, 40::16-little, 1::32-little, 0::32-little, phoff::32-little, 0::32-little,
        0::32-little, ehsize::16-little, phentsize::16-little, phnum::16-little, 0::16-little, 0::16-little,
        0::16-little>>

    phdr =
      <<1::32-little, 0::32-little, 0::32-little, 0::32-little, 0::32-little, 0::32-little, 5::32-little,
        p_align::32-little>>

    ident <> header <> phdr
  end
end
