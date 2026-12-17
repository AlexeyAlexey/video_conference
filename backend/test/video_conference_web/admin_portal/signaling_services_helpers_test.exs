defmodule VideoConferenceWeb.AdminPortal.SignalingServicesHelpersTest do
  use ExUnit.Case, async: false

  alias VideoConferenceWeb.AdminPortal.SignalingServicesHelpers

  test "channel_name_options/0 returns label/value pairs for the fixed list" do
    assert SignalingServicesHelpers.channel_name_options() == [
             {"Shared link conference", "shared_link_conference"},
             {"Phone call", "phone_call"}
           ]
  end

  test "channel_name_label/1 returns human-friendly labels" do
    assert SignalingServicesHelpers.channel_name_label("shared_link_conference") ==
             "Shared link conference"

    assert SignalingServicesHelpers.channel_name_label("phone_call") == "Phone call"
  end
end
