defmodule VideoConferenceWeb.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsJSON do
  @moduledoc """
  Renders the `shared-link-connection-credentials` response —
  `%{uri, topic, token, country_code}` for the participant's join.
  """

  def show(%{credentials: credentials}) do
    %{
      uri: credentials.uri,
      topic: credentials.topic,
      token: credentials.token,
      country_code: credentials.country_code
    }
  end
end
