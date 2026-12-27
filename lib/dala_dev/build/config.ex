defmodule DalaDev.Build.Config do
  @moduledoc false

  @spec load_config() :: keyword()
  def load_config, do: load_config(File.cwd!())

  @spec load_config(String.t()) :: keyword()
  def load_config(project_dir) do
    config_file = Path.join(project_dir, "dala.exs")

    unless File.exists?(config_file) do
      Mix.raise("""
      dala.exs not found in #{project_dir}.

      Run `mix dala.install` to configure your project, or
      `mix dala.doctor` to diagnose your environment.
      """)
    end

    cfg = Config.Reader.read!(config_file) |> Keyword.get(:dala_dev, [])

    elixir_lib = resolve_elixir_lib(cfg[:elixir_lib])
    bundle_id = cfg[:bundle_id] || DalaDev.Config.bundle_id()

    cfg
    |> Keyword.put(:elixir_lib, elixir_lib)
    |> Keyword.put_new(:bundle_id, bundle_id)
  end

  @spec resolve_elixir_lib(term()) :: String.t()
  def resolve_elixir_lib(configured) when is_binary(configured) do
    expanded = Path.expand(configured)
    if File.exists?(expanded), do: configured, else: detect_elixir_lib()
  end

  def resolve_elixir_lib(_), do: detect_elixir_lib()

  @spec detect_elixir_lib() :: String.t()
  def detect_elixir_lib do
    :code.lib_dir(:elixir) |> to_string() |> Path.dirname()
  end

  @spec read_sdk_dir(String.t()) :: {:ok, String.t()} | :error
  def read_sdk_dir(project_dir) do
    path = Path.join([project_dir, "android", "local.properties"])

    with {:ok, content} <- File.read(path),
         [_, raw] <- Regex.run(Regex.compile!("^\\s*sdk\\.dir\\s*=\\s*(.+?)\\s*$", "m"), content) do
      {:ok, expand_sdk_dir(raw)}
    else
      _ -> :error
    end
  end

  defp expand_sdk_dir(raw), do: String.trim(raw) |> Path.expand()
end
