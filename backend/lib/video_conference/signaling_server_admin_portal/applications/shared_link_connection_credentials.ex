defmodule VideoConference.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentials do
  @moduledoc """
  Resolves an application's signaling server connection credentials —
  the websocket `uri`, the `topic` to join, and a signed join JWT —
  for one participant of one shared link.

  The server is rendezvous-selected (HRW) over the application's
  assigned pool in the requested country — or, for the `"any"`
  wildcard, over the whole assigned pool including servers without a
  `country` — via `Applications.signaling_servers/1`. The JWT is signed
  by the portal's first enabled, non-deleted signing key.
  """

  require Logger

  alias VideoConference.Countries
  alias VideoConference.SignalingServerAdminPortal.Applications
  alias VideoConference.SignalingServerAdminPortal.AuthToken
  alias VideoConference.SignalingServerAdminPortal.SigningKeys
  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  @doc """
  Resolves `%{uri, topic, token, country_code}` for one participant of
  one shared link.

  `country_code` is a supported ISO alpha-2 code (`Countries`) or the
  `"any"` wildcard, matched case-insensitively and echoed normalized
  to lowercase.
  `shared_link_id` must be a non-empty string of at most 64 characters
  and `participant_id` an integer — malformed input returns
  `{:error, :invalid_params}`. `exp` is the join JWT's expiry in unix
  seconds.

  Selection is stateless: `channel_name/application_id/shared_link_id`
  is hashed with each server id and the highest-ranked server wins, so
  every participant of a shared link lands on the same signaling server
  while the assigned pool is unchanged. `load` does not participate.

  Only an enabled application resolves — a disabled or missing
  application returns `{:error, :not_found}`, indistinguishable from
  each other. Returns `{:error, :unprocessable_entity, code}` when no
  assigned server matches the normalized `country_code` (`"any"` is
  unsatisfiable only when the application has no assigned servers at
  all) and `{:error, :service_unavailable}` when no usable signing key
  exists or the token cannot be signed.
  """
  def execute(
        application_id: application_id,
        country_code: country_code,
        shared_link_id: shared_link_id,
        participant_id: participant_id,
        exp: exp
      ) do
    with {:ok, application} <-
           Applications.enabled_application(id: application_id),
         {:ok, country_code} <- normalize_country_code(country_code),
         :ok <- validate_shared_link_id(shared_link_id),
         :ok <- validate_participant_id(participant_id),
         {:ok, pool} <- country_pool(application_id, country_code),
         {:ok, signing_key, pem} <- usable_signing_key() do
      server = rendezvous_select(application, shared_link_id, pool)

      case join_token(application, server, shared_link_id, participant_id, exp, signing_key, pem) do
        {:ok, token} ->
          {:ok,
           %{
             uri: socket_scheme() <> "://" <> server.host <> "/socket",
             topic: application.channel_name <> ":" <> topic_postfix(application, shared_link_id),
             token: token,
             country_code: country_code
           }}

        error ->
          error
      end
    end
  end

  defp normalize_country_code(country_code) when is_binary(country_code) do
    normalized = String.downcase(country_code)

    if normalized == "any" or Countries.code_exist?(normalized) do
      {:ok, normalized}
    else
      {:error, :invalid_params}
    end
  end

  defp normalize_country_code(_country_code), do: {:error, :invalid_params}

  defp validate_shared_link_id(shared_link_id)
       when is_binary(shared_link_id) and shared_link_id != "" do
    if String.length(shared_link_id) <=
         Applications.Application.shared_link_id_max_length() do
      :ok
    else
      {:error, :invalid_params}
    end
  end

  defp validate_shared_link_id(_shared_link_id), do: {:error, :invalid_params}

  defp validate_participant_id(participant_id) when is_integer(participant_id), do: :ok
  defp validate_participant_id(_participant_id), do: {:error, :invalid_params}

  defp country_pool(application_id, country_code) do
    pools =
      Applications.signaling_servers(
        application_id: application_id,
        country_codes: pool_codes(country_code)
      )
      |> put_any_pool(country_code == "any")

    case Map.fetch(pools, country_code) do
      {:ok, pool} -> {:ok, pool}
      :error -> {:error, :unprocessable_entity, country_code}
    end
  end

  # "any" resolves over the whole assigned pool, so it widens the fetch
  # to every assigned server; the per-country groups still resolve the
  # concrete codes.
  defp pool_codes("any"), do: []
  defp pool_codes(code), do: [code]

  defp put_any_pool(pools, false), do: pools

  defp put_any_pool(pools, true) do
    case pools |> Map.values() |> List.flatten() do
      [] -> pools
      servers -> Map.put(pools, "any", servers)
    end
  end

  defp usable_signing_key do
    with %SigningKey{} = key <- SigningKeys.first_enabled_signing_key(),
         {:ok, pem} <- SigningKeys.decrypt_signing_key(key) do
      {:ok, key, pem}
    else
      _ -> {:error, :service_unavailable}
    end
  end

  # The `topic` is `topic_prefix <> ":" <> topic_postfix`; the claims
  # carry both parts so a signaling server can recompose or match them.
  defp topic_postfix(application, shared_link_id),
    do: application.id <> "/" <> shared_link_id

  defp rendezvous_select(application, shared_link_id, pool) do
    key = "#{application.channel_name}/#{application.id}/#{shared_link_id}"

    Enum.max_by(pool, fn server -> :crypto.hash(:sha256, key <> ":" <> server.id) end)
  end

  defp join_token(application, server, shared_link_id, participant_id, exp, signing_key, pem) do
    %{
      topic_prefix: application.channel_name,
      topic_postfix: topic_postfix(application, shared_link_id),
      shared_link_id: shared_link_id,
      participant_id: participant_id,
      application_id: application.id,
      host: server.host,
      exp: exp
    }
    |> AuthToken.generate_token(signing_key, pem)
    |> case do
      {:ok, token} ->
        {:ok, token}

      {:error, error} ->
        Logger.error("Failed to mint the signaling join token: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp socket_scheme do
    :video_conference
    |> Application.get_env(:signaling_server_admin_portal, [])
    |> Keyword.get(:socket_scheme)
    |> case do
      scheme when scheme in ["ws", "wss"] -> scheme
      _ -> "wss"
    end
  end
end
