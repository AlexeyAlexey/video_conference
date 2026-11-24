defmodule VideoConference.StreamServerAdminPortal.Applications.StreamServerPublicKeyWasRemoved do
  @moduledoc """
  Domain event emitted when a stream server public key is removed.

  `stream_id` is the removed key's id — the event lands on that key's
  stream as its tombstone. Removal is a soft delete: `deleted_at` is
  the timestamp the write set and `lock_version` its incremented
  version.
  """
  alias VideoConference.StreamServerAdminPortal.Applications.StreamServerPublicKey

  defstruct [:stream_id, :id, :deleted_at, :lock_version]

  @doc """
  Builds the event from a `%StreamServerPublicKey{}`.
  """
  def new(%StreamServerPublicKey{} = key) do
    %__MODULE__{
      stream_id: key.id,
      id: key.id,
      deleted_at: key.deleted_at,
      lock_version: key.lock_version
    }
  end
end
