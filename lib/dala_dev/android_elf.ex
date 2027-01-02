defmodule DalaDev.AndroidElf do
  @moduledoc false

  @min_align 16 * 1024
  @pt_load 1
  @erts_helpers ["erl_child_setup", "epmd", "inet_gethost"]

  @type check :: %{
          path: String.t(),
          ok?: boolean(),
          aligns: [non_neg_integer()],
          min_align: pos_integer(),
          error: term() | nil
        }

  @spec min_align() :: pos_integer()
  def min_align, do: @min_align

  @spec erts_helpers() :: [String.t()]
  def erts_helpers, do: @erts_helpers

  @spec check_file(String.t(), pos_integer()) :: {:ok, check()} | {:error, term()}
  def check_file(path, min_align \\ @min_align) when is_binary(path) and is_integer(min_align) do
    cond do
      not File.exists?(path) ->
        {:error, :enoent}

      not File.regular?(path) ->
        {:error, :not_regular_file}

      true ->
        case File.read(path) do
          {:ok, bin} -> parse_elf(path, bin, min_align)
          {:error, reason} -> {:error, reason}
        end
    end
  end

  @spec check_otp_runtime(String.t(), keyword()) :: %{
          ok?: boolean(),
          checks: [check()],
          missing: [String.t()]
        }
  def check_otp_runtime(otp_dir, opts \\ []) when is_binary(otp_dir) do
    min_align = Keyword.get(opts, :min_align, @min_align)
    required = Keyword.get(opts, :helpers, @erts_helpers)
    erts_bins = otp_dir |> Path.join("erts-*/bin") |> Path.wildcard() |> List.first()

    {checks, missing} =
      Enum.reduce(required, {[], []}, fn helper, {checks_acc, missing_acc} ->
        path = if erts_bins, do: Path.join(erts_bins, helper), else: nil

        cond do
          erts_bins == nil ->
            {checks_acc, [helper | missing_acc]}

          not File.exists?(path) ->
            {checks_acc, [helper | missing_acc]}

          true ->
            case check_file(path, min_align) do
              {:ok, check} ->
                {[check | checks_acc], missing_acc}

              {:error, reason} ->
                {[
                   %{path: path, ok?: false, aligns: [], min_align: min_align, error: reason}
                   | checks_acc
                 ], missing_acc}
            end
        end
      end)

    checks = Enum.reverse(checks)
    missing = Enum.reverse(missing)
    ok? = missing == [] and checks != [] and Enum.all?(checks, & &1.ok?)
    %{ok?: ok?, checks: checks, missing: missing}
  end

  @spec android_otp_16kb_issue(String.t(), keyword()) :: String.t() | nil
  def android_otp_16kb_issue(otp_dir, opts \\ []) when is_binary(otp_dir) do
    case check_otp_runtime(otp_dir, opts) do
      %{ok?: true} -> nil
      %{checks: checks, missing: missing} -> format_runtime_issue(otp_dir, checks, missing, opts)
    end
  end

  @spec format_aligns([non_neg_integer()]) :: String.t()
  def format_aligns([]), do: "(no PT_LOAD)"
  def format_aligns(aligns), do: Enum.map_join(aligns, " ", &format_align/1)

  @spec format_align(non_neg_integer()) :: String.t()
  def format_align(value) when is_integer(value) and value >= 0 do
    "0x" <> Integer.to_string(value, 16)
  end

  @spec misaligned_summary([check()]) :: String.t()
  def misaligned_summary(checks) do
    checks
    |> Enum.reject(& &1.ok?)
    |> Enum.map(fn check ->
      aligns =
        if check.aligns == [],
          do: inspect(check.error || :no_pt_load),
          else: format_aligns(check.aligns)

      "#{Path.basename(check.path)} (pt_load_align=#{aligns})"
    end)
    |> Enum.join(", ")
  end

  @spec scan_paths([String.t()], keyword()) :: [map()]
  def scan_paths(paths, opts \\ []) when is_list(paths) do
    min_align = Keyword.get(opts, :min_align, @min_align)

    paths
    |> Enum.flat_map(&expand_scan_path/1)
    |> Enum.uniq()
    |> Enum.map(fn path ->
      case check_file(path, min_align) do
        {:ok, check} ->
          Map.merge(check, %{source: classify_source(path), remediation: remediation_for(path)})

        {:error, reason} ->
          %{
            path: path,
            ok?: false,
            aligns: [],
            min_align: min_align,
            error: reason,
            source: classify_source(path),
            remediation: remediation_for(path)
          }
      end
    end)
  end

  @spec scan_jni_libs(String.t(), keyword()) :: [map()]
  def scan_jni_libs(project_dir, opts \\ []) when is_binary(project_dir) do
    pattern = Path.join([project_dir, "android", "app", "src", "main", "jniLibs", "**", "*.so"])
    scan_paths([pattern], opts)
  end

  @spec format_scan_diagnostics([map()]) :: [String.t()]
  def format_scan_diagnostics(results) do
    results
    |> Enum.reject(& &1.ok?)
    |> Enum.map(&format_scan_diagnostic/1)
  end

  defp format_scan_diagnostic(result) do
    aligns =
      if result.aligns == [],
        do: inspect(result.error || :no_pt_load),
        else: format_aligns(result.aligns)

    "#{result.path} (#{source_label(result.source)}, pt_load_align=#{aligns}, min=#{format_align(result.min_align)}) — #{result.remediation}"
  end

  defp expand_scan_path(path) do
    matches = Path.wildcard(path)
    candidates = if matches == [], do: [path], else: matches

    Enum.flat_map(candidates, fn candidate ->
      cond do
        File.dir?(candidate) ->
          candidate |> Path.join("**/*") |> Path.wildcard() |> Enum.filter(&File.regular?/1)

        File.regular?(candidate) ->
          [candidate]

        true ->
          [candidate]
      end
    end)
  end

  defp classify_source(path) do
    base = Path.basename(path)

    cond do
      base in ["liberl_child_setup.so", "libepmd.so", "libinet_gethost.so"] -> :otp_runtime
      String.starts_with?(base, "libdala_") -> :dala_rust
      true -> :app_or_third_party
    end
  end

  defp remediation_for(path) do
    case classify_source(path) do
      :otp_runtime ->
        "Rebuild or re-import a 16 KB-compatible Android OTP runtime (`mix dala.otp build --target android-arm64 --otp-source <otp>` or `mix dala.otp import <target> <tarball>`)."

      :dala_rust ->
        "Rebuild Dala Android Rust artifacts with 16 KB linker flags (`mix dala.prebuild --android` or `mix dala.deploy --native --android`)."

      :app_or_third_party ->
        "Rebuild this app/native dependency with 16 KB ELF linker flags (`-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`) or upgrade the third-party dependency that ships it (e.g. CameraX/ML Kit)."
    end
  end

  defp source_label(:otp_runtime), do: "OTP runtime"
  defp source_label(:dala_rust), do: "Dala Rust"
  defp source_label(:app_or_third_party), do: "app/third-party"

  defp format_runtime_issue(otp_dir, checks, missing, opts) do
    target = Keyword.get(opts, :target)
    prefix = if target, do: "Android OTP runtime (#{target})", else: "Android OTP runtime"

    cond do
      missing != [] ->
        "#{prefix} is missing required ERTS helper executables (#{Enum.join(missing, ", ")}) in #{otp_dir}. " <>
          reprovision_hint(target)

      checks == [] ->
        "#{prefix} has no ERTS bin directory in #{otp_dir}. " <> reprovision_hint(target)

      true ->
        bad = misaligned_summary(checks)

        "#{prefix} is not 16 KB ELF-aligned: #{bad}. " <>
          "Android 15+/Google Play requires 16 KB page-size compatible native libraries. " <>
          reprovision_hint(target)
    end
  end

  defp reprovision_hint(nil) do
    "Rebuild or re-import a 16 KB-compatible Android OTP runtime (`mix dala.otp build --target android-arm64 --otp-source <otp>`, or `mix dala.otp import <target> <tarball>`), then retry."
  end

  defp reprovision_hint(target) do
    "Re-provision with `mix dala.otp clear --target #{target}` then `mix dala.otp build --target #{target} --otp-source <otp>` (or import a fixed tarball with `mix dala.otp import #{target} <tarball>`), then retry."
  end

  defp parse_elf(
         path,
         <<0x7F, "ELF", class, data, _version, _osabi, _abi_version, _pad::binary-size(7),
           _rest::binary>> = bin,
         min_align
       ) do
    cond do
      data != 1 -> {:error, {:unsupported_endianness, data}}
      class not in [1, 2] -> {:error, {:unsupported_class, class}}
      true -> parse_elf_body(path, bin, class, min_align)
    end
  end

  defp parse_elf(_path, _bin, _min_align), do: {:error, :not_elf}

  defp parse_elf_body(path, bin, 2, min_align) do
    # ELF64 header starts at 0, total 64 bytes
    case bin do
      <<_ident::binary-size(16), _type::16-little, _machine::16-little, _version::32-little,
        _entry::64-little, phoff::64-little, _shoff::64-little, _flags::32-little,
        _ehsize::16-little, phentsize::16-little, phnum::16-little, _shentsize::16-little,
        _shnum::16-little, _shstrndx::16-little, _::binary>> ->
        read_pt_load_aligns(path, bin, :elf64, phoff, phentsize, phnum, min_align)

      _ ->
        {:error, :truncated_elf_header}
    end
  end

  defp parse_elf_body(path, bin, 1, min_align) do
    case bin do
      <<_ident::binary-size(16), _type::16-little, _machine::16-little, _version::32-little,
        _entry::32-little, phoff::32-little, _shoff::32-little, _flags::32-little,
        _ehsize::16-little, phentsize::16-little, phnum::16-little, _shentsize::16-little,
        _shnum::16-little, _shstrndx::16-little, _::binary>> ->
        read_pt_load_aligns(path, bin, :elf32, phoff, phentsize, phnum, min_align)

      _ ->
        {:error, :truncated_elf_header}
    end
  end

  defp read_pt_load_aligns(path, bin, class, phoff, phentsize, phnum, min_align) do
    aligns =
      0..max(phnum - 1, -1)//1
      |> Enum.reduce([], fn i, acc ->
        off = phoff + i * phentsize

        case read_phdr(class, bin, off, phentsize) do
          {:ok, @pt_load, p_align} -> [p_align | acc]
          {:ok, _type, _align} -> acc
          {:error, _} -> acc
        end
      end)
      |> Enum.reverse()

    ok? = aligns != [] and Enum.all?(aligns, &(&1 >= min_align))
    {:ok, %{path: path, ok?: ok?, aligns: aligns, min_align: min_align, error: nil}}
  end

  defp read_phdr(:elf64, bin, off, phentsize) when phentsize >= 56 do
    case bin do
      <<_::binary-size(off), p_type::32-little, _flags::32-little, _offset::64-little,
        _vaddr::64-little, _paddr::64-little, _filesz::64-little, _memsz::64-little,
        p_align::64-little, _::binary>> ->
        {:ok, p_type, p_align}

      _ ->
        {:error, :truncated_phdr}
    end
  end

  defp read_phdr(:elf32, bin, off, phentsize) when phentsize >= 32 do
    case bin do
      <<_::binary-size(off), p_type::32-little, _offset::32-little, _vaddr::32-little,
        _paddr::32-little, _filesz::32-little, _memsz::32-little, _flags::32-little,
        p_align::32-little, _::binary>> ->
        {:ok, p_type, p_align}

      _ ->
        {:error, :truncated_phdr}
    end
  end

  defp read_phdr(_class, _bin, _off, _phentsize), do: {:error, :truncated_phdr}
end
