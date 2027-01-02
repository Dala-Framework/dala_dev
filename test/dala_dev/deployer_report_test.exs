defmodule DalaDev.DeployerReportTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  alias DalaDev.Deployer

  setup do
    on_exit(fn ->
      Process.delete(:dala_android_discovery_find_exe)
      Process.delete(:dala_android_discovery_adb)
      Process.delete(:dala_android_discovery_sys_cmd)
      Process.delete(:dala_deploy_sys_cmd)
      Process.delete(:dala_deploy_adb_runner)
    end)

    :ok
  end

  test "legacy deploy_all wrapper returns deployed/failed shape" do
    capture_io(fn ->
      {deployed, failed} = Deployer.deploy_all(platforms: [])
      assert deployed == []
      assert failed == []
    end)
  end

  test "unknown --device returns structured error with available ids" do
    _output =
      capture_io(fn ->
        send(
          self(),
          {:report,
           Deployer.deploy_all_report(
             platforms: [:android],
             device: "NOPE",
             discover_android: fn ->
               [
                 %DalaDev.Device{
                   platform: :android,
                   type: :physical,
                   serial: "S1",
                   name: "Pixel",
                   status: :connected
                 }
               ]
             end
           )}
        )
      end)

    assert_receive {:report, report}
    refute report.ok
    assert Enum.any?(report.diagnostics, &(&1.id == "deploy.target.not_found"))
    assert Enum.any?(report.diagnostics, fn d -> d.detail =~ "S1" end)
  end

  test "unauthorized device is reported as skipped and no usable targets fails" do
    _output =
      capture_io(fn ->
        send(
          self(),
          {:report,
           Deployer.deploy_all_report(
             platforms: [:android],
             discover_android: fn ->
               [
                 %DalaDev.Device{
                   platform: :android,
                   type: :physical,
                   serial: "S1",
                   name: "Pixel",
                   status: :unauthorized
                 }
               ]
             end
           )}
        )
      end)

    assert_receive {:report, report}
    refute report.ok
    assert Enum.any?(report.skipped, &(&1.diagnostic.id == "deploy.target.unauthorized"))
    assert Enum.any?(report.results, &(&1.status == :error))
  end
end
