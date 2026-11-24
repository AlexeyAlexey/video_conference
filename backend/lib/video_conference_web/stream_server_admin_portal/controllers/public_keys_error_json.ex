defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysErrorJSON do
  @moduledoc """
  Renders the `%{errors: %{detail: ...}}` error contract for
  `PublicKeysController` and maps each error to its HTTP status:
  a changeset carries its per-field messages in `detail` (400, or
  422 when a constraint failed), malformed-id errors
  (`:invalid_application_id`, `:invalid_public_key_id`) are a 400,
  and status atoms render their reason phrase.
  """

  def error(%{error: %Ecto.Changeset{} = changeset}) do
    detail =
      changeset
      |> Ecto.Changeset.traverse_errors(&translate_error/1)
      |> Enum.map_join("; ", fn {field, messages} ->
        "#{field} #{Enum.join(messages, ", ")}"
      end)

    %{errors: %{detail: detail}}
  end

  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status(%Ecto.Changeset{} = changeset) do
    if constraint_error?(changeset), do: :unprocessable_entity, else: :bad_request
  end

  def status(:invalid_public_key_id), do: :bad_request
  def status(:invalid_application_id), do: :bad_request
  def status(status), do: status

  defp constraint_error?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn {_field, {_msg, opts}} -> Keyword.has_key?(opts, :constraint) end)
  end

  defp translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", to_string(value))
    end)
  end
end
