defmodule VideoConferenceWeb.AdminPortal.SignalingServices.ApiKeysLive do
  use VideoConferenceWeb, :live_view

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceAppApiKey
  alias VideoConferenceWeb.DropdownComponent

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Signaling Service API Keys",
       modal: nil,
       modal_key: nil,
       modal_form: nil
     )}
  end

  def handle_params(params, _uri, socket) do
    app = app(params["app_id"])

    socket =
      socket
      |> assign(:app, app)
      |> assign(:filter_form, to_form(%{"app_id" => selected_id(app)}, as: :filter))
      |> assign(:api_keys, api_keys(app))

    {:noreply, socket}
  end

  defp app(id) when id in [nil, ""], do: nil
  defp app(id), do: SignalingServices.get_app!(id)

  defp selected_id(nil), do: ""
  defp selected_id(%SignalingServiceApp{} = app), do: app.id

  defp api_keys(nil), do: []
  defp api_keys(%SignalingServiceApp{} = app), do: SignalingServices.list_api_keys(app.id)

  def handle_event("open-add-modal", _params, socket) do
    {:noreply,
     assign(socket,
       modal: :add,
       modal_key: nil,
       modal_form:
         to_form(
           %{"name" => "", "api_key" => "", "enabled" => true},
           as: :api_key
         )
     )}
  end

  def handle_event("validate-key", %{"api_key" => api_key_params}, socket) do
    changeset =
      {%{name: nil, api_key: nil, enabled: true},
       %{name: :string, api_key: :string, enabled: :boolean}}
      |> Ecto.Changeset.cast(api_key_params, [:name, :api_key, :enabled])
      |> Ecto.Changeset.validate_required([:name, :api_key])
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :api_key))}
  end

  def handle_event("save-key", %{"api_key" => api_key_params}, socket) do
    attrs = Map.put(api_key_params, "signaling_service_app_id", socket.assigns.app.id)

    case SignalingServices.create_api_key(attrs) do
      {:ok, _api_key} ->
        {:noreply,
         socket
         |> put_flash(:info, "API key added")
         |> close_modal()
         |> assign_api_keys()}

      {:error, %Ecto.Changeset{} = changeset} ->
        # Drop the encrypted :api_key change so the ciphertext is never
        # rendered back into the paste field.
        changeset = Ecto.Changeset.delete_change(changeset, :api_key)
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :api_key))}
    end
  end

  def handle_event("toggle-enabled", %{"id" => id, "enabled" => enabled}, socket) do
    key = Enum.find(socket.assigns.api_keys, &(&1.id == id)) || id

    result =
      if enabled == "true",
        do: SignalingServices.disable_api_key(key),
        else: SignalingServices.enable_api_key(key)

    case result do
      {:ok, _key} ->
        {:noreply, assign_api_keys(socket)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, put_flash(socket, :error, enabled_error(changeset))}
    end
  end

  def handle_event("rename-key", %{"id" => id}, socket) do
    key = SignalingServices.get_api_key!(id)

    {:noreply,
     assign(socket,
       modal: :rename,
       modal_key: key,
       modal_form: to_form(%{"name" => key.name}, as: :rename_key)
     )}
  end

  def handle_event("save-name", %{"rename_key" => %{"name" => name}}, socket) do
    case SignalingServices.rename_api_key(socket.assigns.modal_key, name) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "API key renamed")
         |> close_modal()
         |> assign_api_keys()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :rename_key))}
    end
  end

  def handle_event("delete-key", %{"id" => id}, socket) do
    {:noreply,
     assign(socket,
       modal: :delete,
       modal_key: SignalingServices.get_api_key!(id),
       modal_form: nil
     )}
  end

  def handle_event("confirm-delete", _params, socket) do
    case SignalingServices.delete_api_key(socket.assigns.modal_key) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "API key removed")
         |> close_modal()
         |> assign_api_keys()}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "The API key cannot be removed")
         |> close_modal()}
    end
  end

  def handle_event("close-modal", _params, socket) do
    {:noreply, close_modal(socket)}
  end

  def handle_info({:filter_picked, app_id}, socket) do
    {:noreply, push_patch(socket, to: index_path(app_id))}
  end

  defp close_modal(socket) do
    assign(socket, modal: nil, modal_key: nil, modal_form: nil)
  end

  defp assign_api_keys(socket) do
    assign(socket, :api_keys, api_keys(socket.assigns.app))
  end

  defp index_path(app_id) when app_id in [nil, ""],
    do: "/admin/signaling-service/apps/api-keys"

  defp index_path(app_id),
    do: "/admin/signaling-service/apps/api-keys?app_id=#{app_id}"

  defp app_options(query) do
    for app <- SignalingServices.list_apps(search: query), do: {app.name, app.id}
  end

  defp masked_secret(%SignalingServiceAppApiKey{} = api_key) do
    case SignalingServices.decrypt_api_key(api_key) do
      {:ok, plaintext} -> String.slice(plaintext, 0, 12) <> "…"
      :error -> "—"
    end
  end

  defp enabled_error(changeset) do
    case for {:enabled, {msg, _opts}} <- changeset.errors, do: msg do
      [msg | _] -> msg
      [] -> "The enabled flag cannot be changed"
    end
  end

  defp lock_version_error(form) do
    for {:lock_version, {msg, _opts}} <- form.errors, do: msg
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp modal(assigns) do
    ~H"""
    <div id={@id} class="modal modal-open" role="dialog">
      <div class="modal-box w-11/12 max-w-lg">
        <div class="mb-4 flex items-start justify-between gap-2">
          <h3 class="text-lg font-bold">{@title}</h3>
          <button
            type="button"
            id={"#{@id}-close"}
            phx-click="close-modal"
            class="btn btn-ghost btn-sm btn-square"
            title="Close"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        {render_slot(@inner_block)}
      </div>
      <div class="modal-backdrop" phx-click="close-modal"></div>
    </div>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.admin
      flash={@flash}
      current_scope={@current_scope}
      admin_sidebar_collapsed={@admin_sidebar_collapsed}
    >
      <div class="mx-auto w-full px-2 sm:px-0">
        <.header>
          Signaling Service API Keys
          <:subtitle>Remote saak_ secrets this portal calls the signaling service API with</:subtitle>
          <:actions>
            <.button
              :if={@app}
              id="add-api-key"
              phx-click="open-add-modal"
              class="btn btn-primary btn-sm"
            >
              Add API key
            </.button>
          </:actions>
        </.header>

        <div class="mb-4 max-w-xs">
          <.form for={@filter_form} id="app-filter-form" onsubmit="event.preventDefault()">
            <.live_component
              module={DropdownComponent}
              id="app-filter"
              label="App"
              field={@filter_form[:app_id]}
              options={&app_options/1}
              placeholder="Choose an app"
              searchable
              search_placeholder="Type to filter apps"
              value_key="id"
              on_change={fn id -> send(self(), {:filter_picked, id}) end}
            />
          </.form>
        </div>

        <p :if={@app == nil} id="select-app-prompt" class="py-8 text-center">
          Select an app to manage its API keys
        </p>

        <div :if={@app} id="api-keys-section">
          <p :if={@api_keys == []} id="no-api-keys" class="py-8 text-center">
            No API keys yet
          </p>
          <div :if={@api_keys != []} class="overflow-x-auto">
            <table id="api-keys-table" class="table table-sm sm:table-md">
              <thead>
                <tr>
                  <th>Name</th>
                  <th>Secret</th>
                  <th>Enabled</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={api_key <- @api_keys} id={"api-key-row-#{api_key.id}"}>
                  <td class="whitespace-nowrap">
                    {api_key.name}
                    <button
                      type="button"
                      id={"rename-key-#{api_key.id}"}
                      phx-click="rename-key"
                      phx-value-id={api_key.id}
                      class="btn btn-ghost btn-xs btn-square"
                      title="Rename key"
                    >
                      <.icon name="hero-pencil" class="size-3.5" />
                    </button>
                  </td>
                  <td
                    id={"api-key-secret-#{api_key.id}"}
                    class="font-mono text-xs whitespace-nowrap"
                  >
                    {masked_secret(api_key)}
                  </td>
                  <td>
                    <input
                      type="checkbox"
                      id={"enabled-key-#{api_key.id}"}
                      phx-click="toggle-enabled"
                      phx-value-id={api_key.id}
                      phx-value-enabled={to_string(api_key.enabled)}
                      checked={api_key.enabled}
                      class="checkbox checkbox-sm"
                      title="Toggle enabled"
                    />
                  </td>
                  <td class="text-right whitespace-nowrap">
                    <button
                      id={"delete-key-#{api_key.id}"}
                      type="button"
                      phx-click="delete-key"
                      phx-value-id={api_key.id}
                      class="btn btn-ghost btn-xs text-error"
                    >
                      Remove
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <.modal :if={@modal == :add} id="add-api-key-modal" title="Add API key">
          <p id="add-api-key-app" class="mb-4 text-sm opacity-70">
            {@app.name}
          </p>
          <.form
            for={@modal_form}
            id="api-key-form"
            phx-change="validate-key"
            phx-submit="save-key"
            class="space-y-2"
            autocomplete="off"
            novalidate
          >
            <.input field={@modal_form[:name]} label="Name" required autocomplete="off" />
            <.input
              field={@modal_form[:api_key]}
              label="API key secret"
              required
              placeholder="saak_…"
              autocomplete="off"
            />
            <.input field={@modal_form[:enabled]} type="checkbox" label="Enabled" />
            <div class="modal-action">
              <.button class="btn btn-primary" phx-disable-with="Saving...">Save</.button>
            </div>
          </.form>
        </.modal>

        <.modal :if={@modal == :rename and @modal_key} id="rename-key-modal" title="Rename key">
          <.form
            for={@modal_form}
            id="rename-key-form"
            phx-submit="save-name"
            autocomplete="off"
            novalidate
          >
            <.input field={@modal_form[:name]} label="Name" required autocomplete="off" />
            <p :for={msg <- lock_version_error(@modal_form)} class="text-sm text-error">
              {msg}
            </p>
            <div class="modal-action">
              <.button class="btn btn-primary" phx-disable-with="Saving...">Save</.button>
            </div>
          </.form>
        </.modal>

        <.modal :if={@modal == :delete and @modal_key} id="delete-key-modal" title="Remove API key">
          <p id="delete-key-message">
            Remove {@modal_key.name}? Its stored secret will be wiped.
          </p>
          <div class="modal-action">
            <.button
              id="confirm-delete-key"
              phx-click="confirm-delete"
              class="btn btn-error"
              phx-disable-with="Removing..."
            >
              Remove
            </.button>
            <.button id="cancel-delete-key" phx-click="close-modal" class="btn btn-ghost">
              Cancel
            </.button>
          </div>
        </.modal>
      </div>
    </Layouts.admin>
    """
  end
end
