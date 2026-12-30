defmodule DalaDev.Deploy.IosTest do
  use ExUnit.Case, async: false

  alias DalaDev.Deploy.Ios
  alias DalaDev.Device

  setup do
    tmp =
      Path.join(System.tmp_dir!(), "dala_ios_deploy_test_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)
    System.put_env("DALA_SIM_RUNTIME_DIR", tmp)
    Process.put(:dala_ios_deploy_sys_cmd, &System.cmd/3)

    on_exit(fn ->
      Process.delete(:dala_ios_deploy_sys_cmd)
      System.delete_env("DALA_SIM_RUNTIME_DIR")
      File.rm_rf(tmp)
    end)

    %{tmp: tmp}
  end

  test "deploys simulator beams into runtime dir without restart", %{tmp: tmp} do
    beam_src = Path.join(tmp, "src_beams")
    File.mkdir_p!(beam_src)
    File.write!(Path.join(beam_src, "fake.beam"), "beam")

    device = %Device{
      platform: :ios,
      type: :simulator,
      name: "Sim",
      serial: "UDID-1",
      status: :connected
    }

    assert {:ok, ^device} = Ios.deploy(device, [beam_src], restart: false)

    app_name = Mix.Project.config()[:app] |> to_string()
    dest = Path.join([tmp, "otp", app_name, "fake.beam"])
    assert File.exists?(dest)
  end

  test "writes beam flags when provided", %{tmp: tmp} do
    beam_src = Path.join(tmp, "src_beams2")
    File.mkdir_p!(beam_src)
    File.write!(Path.join(beam_src, "fake.beam"), "beam")

    device = %Device{
      platform: :ios,
      type: :simulator,
      name: "Sim",
      serial: "UDID-2",
      status: :connected
    }

    assert {:ok, _} = Ios.deploy(device, [beam_src], restart: false, beam_flags: "+K true")
    app_name = Mix.Project.config()[:app] |> to_string()
    flags = Path.join([tmp, "otp", app_name, "dala_beam_flags"])
    assert File.read!(flags) == "+K true"
  end

  test "physical deploy succeeds with mocked commands", %{tmp: tmp} do
    beam_src = Path.join(tmp, "src_beams_phys")
    File.mkdir_p!(beam_src)
    File.write!(Path.join(beam_src, "fake.beam"), "beam")

    Process.put(:dala_ios_deploy_sys_cmd, fn _cmd, _args, _opts -> {"", 0} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "00008110-000A",
      status: :connected
    }

    assert {:ok, ^device} = Ios.deploy(device, [beam_src], restart: false, beam_flags: "+K true")
  end

  test "physical deploy errors for WiFi-only IP serial" do
    Process.put(:dala_ios_deploy_sys_cmd, fn _cmd, _args, _opts -> {"", 1} end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "192.168.1.23",
      status: :connected
    }

    assert {:error, msg} = catch_throw(Ios.deploy(device, [], restart: false))
    assert msg =~ "WiFi" or msg =~ "reachable"
  end

  test "physical deploy reports missing app install when devicectl copy fails", %{tmp: tmp} do
    beam_src = Path.join(tmp, "src_beams_phys2")
    File.mkdir_p!(beam_src)
    File.write!(Path.join(beam_src, "fake.beam"), "beam")

    Process.put(:dala_ios_deploy_sys_cmd, fn
      "cp", _args, _opts -> {"", 0}
      "xcrun", _args, _opts -> {"ContainerLookupErrorDomain: nope", 1}
      _cmd, _args, _opts -> {"", 0}
    end)

    device = %Device{
      platform: :ios,
      type: :physical,
      name: "iPhone",
      serial: "00008110-000B",
      status: :connected
    }

    assert {:error, msg} = Ios.deploy(device, [beam_src], restart: false)
    assert msg =~ "not installed"
  end
end
