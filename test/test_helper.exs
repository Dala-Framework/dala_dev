Code.require_file("support/doctor_case.exs", __DIR__)

ExUnit.start(exclude: [:integration, :slow_discovery])
