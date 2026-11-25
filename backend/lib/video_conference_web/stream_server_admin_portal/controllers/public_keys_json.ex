defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysJSON do
  alias VideoConference.StreamServerAdminPortal.Applications.StreamServerPublicKey

  def index(%{keys: keys}) do
    Enum.map(keys, &key_entry/1)
  end

  def key_id(%{key: %StreamServerPublicKey{id: id}}) do
    %{key_id: id}
  end

  def get(%{key: %StreamServerPublicKey{} = key}) do
    key_entry(key)
  end

  defp key_entry(%StreamServerPublicKey{} = key) do
    %{
      key_id: key.id,
      key: key.key,
      name: key.name,
      description: key.description,
      algorithm: key.algorithm,
      external_id: key.external_id,
      enabled: key.enabled
    }
  end
end
