defmodule DalaDev.ProvisionTest do
  use ExUnit.Case, async: true

  alias DalaDev.Provision

  test "diagnose_xcodebuild_failure/1 returns nil for unknown output" do
    assert Provision.diagnose_xcodebuild_failure("all good") == nil
  end

  test "diagnose_xcodebuild_failure/1 detects invalid app id name" do
    {label, snippet, _hint} =
      Provision.diagnose_xcodebuild_failure("The attribute 'name' is invalid: 'XC bad_name'")

    assert label =~ "App ID display name"
    assert snippet =~ "attribute 'name' is invalid"
  end
end
