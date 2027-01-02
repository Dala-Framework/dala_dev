defmodule DalaDev.DoctorTest do
  use DalaDev.DoctorCase

  alias DalaDev.{Diagnostic, Doctor}
  alias DalaDev.Doctor.Report

  test "run/1 prints doctor sections", %{tmp: tmp} do
    make_healthy_project(tmp)
    healthy_mocks()
    File.cd!(tmp)

    result = capture_run(fn -> Doctor.run(["--section", "Tools", "--section", "Project"]) end)
    assert {:ok, :ok} = result.outcome

    assert result.stdout =~ "Dala Doctor"
    assert result.stdout =~ "Tools"
    assert result.stdout =~ "Project"
    assert result.stdout =~ "All checks passed"
  end

  test "report/1 returns structured diagnostics grouped in stable sections", %{tmp: tmp} do
    make_healthy_project(tmp)
    healthy_mocks()

    report = Doctor.report(cwd: tmp)

    assert %Report{} = report
    assert Enum.map(report.sections, & &1.name) == Doctor.section_names()

    assert Enum.all?(report.sections, fn %{name: name, diagnostics: diagnostics} ->
             is_binary(name) and Enum.all?(diagnostics, &match?(%Diagnostic{}, &1))
           end)

    assert Report.counts(report) == %{
             ok: length(report.diagnostics),
             warn: 0,
             error: 0
           }

    assert Report.any_error?(report) == false
    refute Report.warning_only?(report)

    assert Enum.all?(report.diagnostics, fn %Diagnostic{
                                              id: id,
                                              summary: summary,
                                              remediation: remediation
                                            } ->
             is_binary(id) and String.starts_with?(id, "doctor.") and summary != "" and
               (is_nil(remediation) or remediation == [])
           end)

    ids = Enum.map(report.diagnostics, & &1.id)

    for expected <- [
          "doctor.tools.adb",
          "doctor.tools.adb_health",
          "doctor.tools.xcodebuild",
          "doctor.tools.android_java",
          "doctor.tools.android_sdk",
          "doctor.tools.android_gradle",
          "doctor.project.dala_exs",
          "doctor.project.dala_dir",
          "doctor.project.elixir_lib",
          "doctor.project.bundle_id",
          "doctor.build.deps",
          "doctor.build.compiled",
          "doctor.otp_cache.android",
          "doctor.otp_cache.ios_sim",
          "doctor.devices.android",
          "doctor.environment.port_4200"
        ] do
      assert expected in ids, "expected stable diagnostic id #{expected} in report"
    end

    map = Report.to_map(report)
    assert map["ok"] == true
    assert map["exit_code"] == 0
    assert map["summary"]["error"] == 0
    assert map["summary"]["warn"] == 0
    assert map["summary"]["ok"] == length(report.diagnostics)
    assert Enum.map(map["sections"], & &1["name"]) == Doctor.section_names()
    assert is_list(map["diagnostics"])

    assert {:ok, decoded} = map |> Jason.encode!() |> Jason.decode()
    assert decoded["ok"] == true
    assert decoded["exit_code"] == 0

    assert Enum.all?(decoded["sections"], fn section ->
             is_binary(section["name"]) and is_list(section["diagnostics"]) and
               Enum.all?(section["diagnostics"], fn d ->
                 is_binary(d["id"]) and d["severity"] in ["ok", "warn", "error"] and
                   is_binary(d["summary"]) and is_list(d["remediation"]) and is_map(d["data"])
               end)
           end)
  end

  test "report/1 selects sections with opts[:sections] and platform filters", %{tmp: tmp} do
    make_healthy_project(tmp)
    healthy_mocks()

    report = Doctor.report(cwd: tmp, sections: ["Build"])
    assert Enum.map(report.sections, & &1.name) == ["Build"]

    android = Doctor.report(cwd: tmp, platforms: [:android])
    ios = Doctor.report(cwd: tmp, platforms: [:ios])

    assert find_diagnostic(android, "doctor.tools.adb")
    refute find_diagnostic(android, "doctor.tools.xcrun")

    assert find_diagnostic(ios, "doctor.tools.xcrun")
    refute find_diagnostic(ios, "doctor.tools.adb")
    refute find_diagnostic(ios, "doctor.tools.android_java")
  end
end
