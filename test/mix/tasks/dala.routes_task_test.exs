defmodule Mix.Tasks.Dala.RoutesTaskTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev = Application.get_env(:dala_dev, :routes_task_hooks)
    cwd = File.cwd!()

    on_exit(fn ->
      File.cd!(cwd)

      if prev,
        do: Application.put_env(:dala_dev, :routes_task_hooks, prev),
        else: Application.delete_env(:dala_dev, :routes_task_hooks)
    end)

    :ok
  end

  test "reports valid navigation references" do
    dir = Path.join(System.tmp_dir!(), "dala_routes_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "lib"))

    File.write!(Path.join(dir, "lib/sample.ex"), """
    defmodule Sample do
      def go(socket), do: Dala.Socket.push_screen(socket, Enum)
    end
    """)

    File.cd!(dir)

    Application.put_env(:dala_dev, :routes_task_hooks, %{compile: fn -> :ok end})
    output = capture_io(fn -> Mix.Tasks.Dala.Routes.run([]) end)
    assert output =~ "navigation reference(s) valid"
  end

  test "reports unresolved destinations" do
    dir = Path.join(System.tmp_dir!(), "dala_routes_bad_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "lib"))

    File.write!(Path.join(dir, "lib/sample.ex"), """
    defmodule Sample do
      def go(socket), do: Dala.Socket.push_screen(socket, No.Such.Module)
    end
    """)

    File.cd!(dir)

    Application.put_env(:dala_dev, :routes_task_hooks, %{compile: fn -> :ok end})
    output = capture_io(fn -> Mix.Tasks.Dala.Routes.run([]) end)
    assert output =~ "unresolvable navigation destination"
  end
end
