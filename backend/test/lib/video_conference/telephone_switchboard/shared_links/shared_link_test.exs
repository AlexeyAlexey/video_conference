defmodule VideoConference.TelephoneSwitchboard.SharedLinks.SharedLinkTest do
  use VideoConference.DataCase

  import VideoConference.TelephoneSwitchboard.SharedLinksFixtures
  import VideoConference.AccountsFixtures

  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink

  describe "password validation" do
    test "validates password for shared link with password" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      assert SharedLink.valid_password?(shared_link, "secret123")
      refute SharedLink.valid_password?(shared_link, "wrongpassword")
    end

    test "valid_password? returns false for non-matching password" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => "sssssssssssssss",
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      refute SharedLink.valid_password?(shared_link, "wrongpass")
    end
  end

  describe "password required" do
    test "required" do
      assert SharedLink.password_required(%SharedLink{password_required: true})
    end

    test "not required" do
      assert SharedLink.password_required(%SharedLink{password_required: false}) == false
    end
  end

  describe "country" do
    test "is left unset when not provided" do
      phone = create_phone_account(unique_phone())

      shared_link =
        create_shared_link(%{
          "name" => "Test Link",
          "link_id" => generate_shared_link_link_id(),
          "phone_id" => phone.id,
          "password_required" => false
        })

      assert shared_link.country == nil
    end

    test "stores a supported country" do
      phone = create_phone_account(unique_phone())

      shared_link =
        create_shared_link(%{
          "name" => "Test Link",
          "link_id" => generate_shared_link_link_id(),
          "phone_id" => phone.id,
          "country" => "de",
          "password_required" => false
        })

      assert shared_link.country == "de"
    end

    test "rejects unsupported countries" do
      phone = create_phone_account(unique_phone())

      for country <- ["any", "xx"] do
        changeset =
          SharedLink.changeset(%SharedLink{}, %{
            "name" => "Test Link",
            "link_id" => generate_shared_link_link_id(),
            "phone_id" => phone.id,
            "country" => country,
            "password_required" => false
          })

        refute changeset.valid?
        assert %{country: ["is invalid"]} = errors_on(changeset)
      end
    end
  end
end
