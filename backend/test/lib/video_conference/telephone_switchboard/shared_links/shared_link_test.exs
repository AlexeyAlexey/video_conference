defmodule VideoConference.TelephoneSwitchboard.SharedLinks.SharedLinkTest do
  use VideoConference.DataCase

  import VideoConference.TelephoneSwitchboard.SharedLinksFixtures
  import VideoConference.AccountsFixtures

  alias VideoConference.Repo
  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink

  describe "link_id validation" do
    test "rejects a link_id longer than 22 characters" do
      phone = create_phone_account(unique_phone())

      changeset =
        SharedLink.changeset(%SharedLink{}, %{
          "name" => "Test Link",
          "link_id" => String.duplicate("a", 23),
          "phone_id" => phone.id,
          "password_required" => false
        })

      refute changeset.valid?
      assert %{link_id: ["should be at most 22 character(s)"]} = errors_on(changeset)
    end

    test "rejects a missing or empty link_id" do
      phone = create_phone_account(unique_phone())

      for link_id <- [nil, ""] do
        changeset =
          SharedLink.changeset(%SharedLink{}, %{
            "name" => "Test Link",
            "link_id" => link_id,
            "phone_id" => phone.id,
            "password_required" => false
          })

        refute changeset.valid?
        assert %{link_id: ["can't be blank"]} = errors_on(changeset)
      end
    end

    test "rejects a duplicate link_id under a different phone" do
      phone1 = create_phone_account(unique_phone())
      phone2 = create_phone_account(unique_phone())
      link_id = generate_shared_link_link_id()

      create_shared_link(%{
        "name" => "First Link",
        "link_id" => link_id,
        "phone_id" => phone1.id,
        "password_required" => false
      })

      assert {:error, changeset} =
               %SharedLink{}
               |> SharedLink.changeset(%{
                 "name" => "Second Link",
                 "link_id" => link_id,
                 "phone_id" => phone2.id,
                 "password_required" => false
               })
               |> Repo.insert()

      assert %{link_id: ["has already been taken"]} = errors_on(changeset)
    end
  end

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
