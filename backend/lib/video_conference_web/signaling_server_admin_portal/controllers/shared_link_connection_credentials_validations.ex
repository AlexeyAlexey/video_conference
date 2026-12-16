defmodule VideoConferenceWeb.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsValidations do
  @moduledoc """
  Validates the `POST /shared-link-connection-credentials` request body
  for `SharedLinkConnectionCredentialsController`: `country_code` must be a string,
  `shared_link_id` a non-empty string of at most 64 characters, and
  `participant_id` an integer. Value semantics (a resolvable country
  code, an assigned server, a usable signing key) are checked by
  `Applications.SharedLinkConnectionCredentials`. Returns `:ok` or
  `{:error, :bad_request}`.
  """

  alias VideoConference.SignalingServerAdminPortal.Applications.Application

  def validate(%{
        "country_code" => country_code,
        "shared_link_id" => shared_link_id,
        "participant_id" => participant_id
      })
      when is_binary(country_code) and is_binary(shared_link_id) and
             is_integer(participant_id) do
    if shared_link_id != "" and
         String.length(shared_link_id) <= Application.shared_link_id_max_length() do
      :ok
    else
      {:error, :bad_request}
    end
  end

  def validate(_params), do: {:error, :bad_request}
end
