defmodule VideoConferenceWeb.AdminPortal.StreamServiceSigningKeysLive do
  use VideoConferenceWeb, :live_view

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConferenceWeb.DropdownComponent

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Stream Service Signing Keys",
       modal: nil,
       modal_key: nil,
       modal_form: nil,
       modal_mode: :paste
     )}
  end

  def handle_params(params, _uri, socket) do
    app = app(params["app_id"])

    socket =
      socket
      |> assign(:app, app)
      |> assign(:app_has_enabled_api_key, app_has_enabled_api_key?(app))
      |> assign(:filter_form, to_form(%{"app_id" => selected_id(app)}, as: :filter))
      |> assign(:signing_keys, signing_keys(app))

    {:noreply, socket}
  end

  defp app(id) when id in [nil, ""], do: nil
  defp app(id), do: StreamService.get_app!(id)

  defp selected_id(nil), do: ""
  defp selected_id(%StreamServiceApp{} = app), do: app.id

  defp app_has_enabled_api_key?(nil), do: false

  defp app_has_enabled_api_key?(%StreamServiceApp{} = app),
    do: StreamService.has_enabled_api_key?(app.id)

  defp signing_keys(nil), do: []
  defp signing_keys(%StreamServiceApp{} = app), do: StreamService.list_signing_keys(app.id)

  defp key_form_types do
    %{
      name: :string,
      key_id: :string,
      algorithm: :string,
      public_key: :string,
      private_key: :string,
      enabled: :boolean
    }
  end

  defp key_form(params) do
    {%{
       name: nil,
       key_id: nil,
       algorithm: "RS256",
       public_key: nil,
       private_key: nil,
       enabled: true
     }, key_form_types()}
    |> Ecto.Changeset.cast(params, [
      :name,
      :key_id,
      :algorithm,
      :public_key,
      :private_key,
      :enabled
    ])
    |> to_form(as: :signing_key)
  end

  def handle_event("open-add-modal", _params, socket) do
    {:noreply,
     assign(socket,
       modal: :add,
       modal_key: nil,
       modal_mode: :paste,
       modal_form:
         key_form(%{
           "name" => "",
           "key_id" => "",
           "algorithm" => "RS256",
           "public_key" => "",
           "private_key" => "",
           "enabled" => true
         })
     )}
  end

  def handle_event("set-mode", %{"mode" => mode}, socket) when mode in ["paste", "generate"] do
    {:noreply, assign(socket, :modal_mode, String.to_existing_atom(mode))}
  end

  def handle_event("validate-key", %{"signing_key" => params}, socket) do
    changeset =
      {%{
         name: nil,
         key_id: nil,
         algorithm: "RS256",
         public_key: nil,
         private_key: nil,
         enabled: true
       }, key_form_types()}
      |> Ecto.Changeset.cast(params, [
        :name,
        :key_id,
        :algorithm,
        :public_key,
        :private_key,
        :enabled
      ])
      |> Ecto.Changeset.validate_required([:name])
      |> Ecto.Changeset.validate_inclusion(
        :algorithm,
        StreamServiceSigningKey.supported_algorithms()
      )
      |> Ecto.Changeset.validate_change(:key_id, fn :key_id, key_id ->
        if StreamServiceSigningKey.valid_key_id?(key_id),
          do: [],
          else: [key_id: "must be a valid UUID"]
      end)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :signing_key))}
  end

  def handle_event("save-key", %{"signing_key" => params}, socket) do
    attrs = Map.put(params, "stream_service_app_id", socket.assigns.app.id)

    result =
      if socket.assigns.modal_mode == :generate,
        do: StreamService.generate_signing_key(attrs),
        else: StreamService.create_signing_key(attrs)

    case result do
      {:ok, key, _public_pem} ->
        {:noreply,
         socket
         |> put_flash(
           :info,
           "Signing key generated — register the public key in the stream server admin portal"
         )
         |> assign(modal: :reveal, modal_key: key, modal_form: nil, modal_mode: :paste)
         |> assign_signing_keys()}

      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "Signing key added")
         |> close_modal()
         |> assign_signing_keys()}

      {:error, %Ecto.Changeset{} = changeset} ->
        # Drop the encrypted :private_key change so the ciphertext is never
        # rendered back into the paste field.
        changeset = Ecto.Changeset.delete_change(changeset, :private_key)
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :signing_key))}

      error ->
        {:noreply, put_flash(socket, :error, remote_error(error))}
    end
  end

  def handle_event("publish-key", %{"id" => id}, socket) do
    key = StreamService.get_signing_key!(id)

    case StreamService.publish_signing_key(socket.assigns.app, key) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "Signing key published")
         |> assign_signing_keys()}

      {:error, %Ecto.Changeset{}} ->
        {:noreply, put_flash(socket, :error, "The signing key cannot be published")}

      error ->
        {:noreply, put_flash(socket, :error, remote_error(error))}
    end
  end

  def handle_event("toggle-enabled", %{"id" => id, "enabled" => enabled}, socket) do
    key = Enum.find(socket.assigns.signing_keys, &(&1.id == id)) || id

    result =
      if enabled == "true",
        do: StreamService.disable_signing_key(key),
        else: StreamService.enable_signing_key(key)

    case result do
      {:ok, _key} ->
        {:noreply, assign_signing_keys(socket)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, put_flash(socket, :error, enabled_error(changeset))}

      error ->
        {:noreply, put_flash(socket, :error, remote_error(error))}
    end
  end

  def handle_event("rename-key", %{"id" => id}, socket) do
    key = StreamService.get_signing_key!(id)

    {:noreply,
     assign(socket,
       modal: :rename,
       modal_key: key,
       modal_form: to_form(%{"name" => key.name}, as: :rename_key)
     )}
  end

  def handle_event("save-name", %{"rename_key" => %{"name" => name}}, socket) do
    case StreamService.rename_signing_key(socket.assigns.modal_key, name) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "Signing key renamed")
         |> close_modal()
         |> assign_signing_keys()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :rename_key))}
    end
  end

  def handle_event("edit-key-id", %{"id" => id}, socket) do
    key = StreamService.get_signing_key!(id)

    {:noreply,
     assign(socket,
       modal: :key_id,
       modal_key: key,
       modal_form: to_form(%{"key_id" => key.key_id || ""}, as: :key_id_form)
     )}
  end

  def handle_event("save-key-id", %{"key_id_form" => %{"key_id" => key_id}}, socket) do
    key = socket.assigns.modal_key
    submitted = String.trim(key_id)

    store_key_id(socket, key, submitted)
  end

  def handle_event("reveal-key", %{"id" => id}, socket) do
    {:noreply,
     assign(socket,
       modal: :reveal,
       modal_key: StreamService.get_signing_key!(id),
       modal_form: nil
     )}
  end

  def handle_event("delete-key", %{"id" => id}, socket) do
    {:noreply,
     assign(socket,
       modal: :delete,
       modal_key: StreamService.get_signing_key!(id),
       modal_form: nil
     )}
  end

  def handle_event("confirm-delete", _params, socket) do
    case StreamService.delete_signing_key(socket.assigns.modal_key) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "Signing key removed")
         |> close_modal()
         |> assign_signing_keys()}

      {:error, %Ecto.Changeset{}} ->
        {:noreply,
         socket
         |> put_flash(:error, "The signing key cannot be removed")
         |> close_modal()}

      error ->
        {:noreply,
         socket
         |> put_flash(:error, remote_error(error))
         |> close_modal()}
    end
  end

  def handle_event("close-modal", _params, socket) do
    {:noreply, close_modal(socket)}
  end

  def handle_info({:filter_picked, app_id}, socket) do
    {:noreply, push_patch(socket, to: index_path(app_id))}
  end

  def handle_info({:algorithm_picked, algorithm}, socket) do
    changeset =
      socket.assigns.modal_form.source
      |> Ecto.Changeset.put_change(:algorithm, algorithm)
      |> Map.update!(:errors, &Keyword.delete(&1, :algorithm))

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :signing_key))}
  end

  defp store_key_id(socket, key, key_id) do
    case StreamService.set_signing_key_id(key, key_id) do
      {:ok, _key} ->
        {:noreply,
         socket
         |> put_flash(:info, "Key ID updated")
         |> close_modal()
         |> assign_signing_keys()}

      {:error, %Ecto.Changeset{}} ->
        {:noreply,
         socket
         |> put_flash(:error, "The key id cannot be changed")
         |> close_modal()}

      error ->
        {:noreply,
         socket
         |> put_flash(:error, remote_error(error))
         |> close_modal()}
    end
  end

  defp close_modal(socket) do
    assign(socket,
      modal: nil,
      modal_key: nil,
      modal_form: nil,
      modal_mode: :paste
    )
  end

  defp assign_signing_keys(socket) do
    assign(socket, :signing_keys, signing_keys(socket.assigns.app))
  end

  defp index_path(app_id) when app_id in [nil, ""],
    do: "/admin/stream-service/apps/signing-keys"

  defp index_path(app_id),
    do: "/admin/stream-service/apps/signing-keys?app_id=#{app_id}"

  defp app_options(query) do
    for app <- StreamService.list_apps(search: query), do: {app.name, app.id}
  end

  defp algorithm_options do
    for alg <- StreamServiceSigningKey.supported_algorithms(), do: {alg, alg}
  end

  defp masked_public_key(%StreamServiceSigningKey{public_key: public_key}) do
    String.slice(public_key || "", 0, 24) <> "…"
  end

  defp enabled_error(changeset) do
    case changeset.errors[:key_id] || changeset.errors[:enabled] do
      {msg, _opts} -> msg
      _ -> "The enabled flag cannot be changed"
    end
  end

  defp remote_error({:error, :no_enabled_api_key}), do: "No enabled API key"
  defp remote_error({:error, :already_published}), do: "Key is already published"

  defp remote_error({:error, :invalid_key_id}), do: "Key id must be a valid UUID"

  defp remote_error({:error, {:remote_mismatch, :public_key}}),
    do: "Remote server has a wrong public_key value"

  defp remote_error({:error, {:remote_mismatch, field, local, remote}}),
    do:
      "Remote server has a wrong #{field} value (remote: #{inspect(remote)}, key: #{inspect(local)})"

  defp remote_error({:error, 404, _body}),
    do: "Remote public key not found — the key id may be stale"

  defp remote_error({:error, status, _body}) when is_integer(status),
    do: "Remote request failed (status #{status})"

  defp remote_error(_error), do: "Remote request failed"

  defp key_id_edit_title(key) do
    if StreamServiceSigningKey.published?(key),
      do: "Key is already published",
      else: "Edit key id"
  end

  defp publish_disabled_reason(%StreamServiceSigningKey{} = key, has_credential) do
    cond do
      StreamServiceSigningKey.published?(key) -> "Key is already published"
      not has_credential -> "No enabled API key"
      true -> nil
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
          Stream Service Signing Keys
          <:subtitle>Private halves of the JWT signing key pairs, per app</:subtitle>
          <:actions>
            <.button
              :if={@app}
              id="add-signing-key"
              phx-click="open-add-modal"
              class="btn btn-primary btn-sm"
            >
              Add signing key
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
          Select an app to manage its signing keys
        </p>

        <div :if={@app} id="signing-keys-section">
          <p :if={@signing_keys == []} id="no-signing-keys" class="py-8 text-center">
            No signing keys yet
          </p>
          <div :if={@signing_keys != []} class="overflow-x-auto">
            <table id="signing-keys-table" class="table table-sm sm:table-md">
              <thead>
                <tr>
                  <th>Name</th>
                  <th>Key ID</th>
                  <th>Algorithm</th>
                  <th>Public key</th>
                  <th>Enabled</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={key <- @signing_keys} id={"signing-key-row-#{key.id}"}>
                  <td class="whitespace-nowrap">
                    {key.name}
                    <button
                      type="button"
                      id={"rename-key-#{key.id}"}
                      phx-click="rename-key"
                      phx-value-id={key.id}
                      class="btn btn-ghost btn-xs btn-square"
                      title="Rename key"
                    >
                      <.icon name="hero-pencil" class="size-3.5" />
                    </button>
                  </td>
                  <td class="whitespace-nowrap font-mono text-xs">
                    {key.key_id || "—"}
                    <span
                      id={"edit-keyid-wrapper-#{key.id}"}
                      title={key_id_edit_title(key)}
                      class="inline-block"
                    >
                      <button
                        type="button"
                        id={"edit-keyid-#{key.id}"}
                        phx-click="edit-key-id"
                        phx-value-id={key.id}
                        class="btn btn-ghost btn-xs btn-square"
                        disabled={StreamServiceSigningKey.published?(key)}
                      >
                        <.icon name="hero-pencil" class="size-3.5" />
                      </button>
                    </span>
                  </td>
                  <td class="whitespace-nowrap font-mono text-xs">{key.algorithm}</td>
                  <td>
                    <button
                      type="button"
                      id={"reveal-key-#{key.id}"}
                      phx-click="reveal-key"
                      phx-value-id={key.id}
                      class="font-mono text-xs whitespace-nowrap btn btn-ghost btn-xs"
                      title="Reveal public key"
                    >
                      {masked_public_key(key)}
                    </button>
                  </td>
                  <td>
                    <input
                      type="checkbox"
                      id={"enabled-key-#{key.id}"}
                      phx-click="toggle-enabled"
                      phx-value-id={key.id}
                      phx-value-enabled={to_string(key.enabled)}
                      checked={key.enabled}
                      class="checkbox checkbox-sm"
                      title="Toggle enabled"
                    />
                  </td>
                  <td class="text-right whitespace-nowrap">
                    <div id={"key-actions-#{key.id}"} class="inline-block">
                      <button
                        type="button"
                        id={"key-actions-button-#{key.id}"}
                        popovertarget={"key-actions-menu-#{key.id}"}
                        style={"anchor-name:--key-actions-#{key.id}"}
                        class="btn btn-ghost btn-xs btn-square"
                        title="Key actions"
                      >
                        <.icon name="hero-ellipsis-vertical" class="size-4" />
                      </button>
                      <ul
                        popover
                        id={"key-actions-menu-#{key.id}"}
                        style={
                          "position-anchor:--key-actions-#{key.id}; position-try-fallbacks: flip-block"
                        }
                        class="dropdown dropdown-end menu w-28 rounded-box border border-base-300 bg-base-100 p-2 shadow"
                      >
                        <% publish_reason =
                          publish_disabled_reason(key, @app_has_enabled_api_key) %>
                        <li class={if publish_reason, do: "disabled"}>
                          <span
                            id={"publish-key-wrapper-#{key.id}"}
                            title={publish_reason}
                            class={["block", publish_reason && "opacity-50 cursor-not-allowed"]}
                          >
                            <button
                              type="button"
                              id={"publish-key-#{key.id}"}
                              phx-click="publish-key"
                              phx-value-id={key.id}
                              disabled={publish_reason != nil}
                              popovertarget={"key-actions-menu-#{key.id}"}
                              popovertargetaction="hide"
                            >
                              Publish
                            </button>
                          </span>
                        </li>
                        <li>
                          <button
                            type="button"
                            id={"delete-key-#{key.id}"}
                            phx-click="delete-key"
                            phx-value-id={key.id}
                            popovertarget={"key-actions-menu-#{key.id}"}
                            popovertargetaction="hide"
                            class="text-error"
                          >
                            Remove
                          </button>
                        </li>
                      </ul>
                    </div>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <.modal :if={@modal == :add} id="add-signing-key-modal" title="Add signing key">
          <p id="add-signing-key-app" class="mb-4 text-sm opacity-70">
            {@app.name}
          </p>
          <div class="mb-4 flex gap-2" role="tablist">
            <button
              type="button"
              id="key-mode-paste"
              phx-click="set-mode"
              phx-value-mode="paste"
              class={["btn btn-sm", @modal_mode == :paste && "btn-primary"]}
            >
              Paste keys
            </button>
            <button
              type="button"
              id="key-mode-generate"
              phx-click="set-mode"
              phx-value-mode="generate"
              class={["btn btn-sm", @modal_mode == :generate && "btn-primary"]}
            >
              Generate
            </button>
          </div>
          <.form
            for={@modal_form}
            id="signing-key-form"
            phx-change="validate-key"
            phx-submit="save-key"
            class="space-y-2"
            autocomplete="off"
            novalidate
          >
            <.input field={@modal_form[:name]} label="Name" required autocomplete="off" />
            <.live_component
              module={DropdownComponent}
              id="algorithm"
              label="Algorithm"
              field={@modal_form[:algorithm]}
              options={algorithm_options()}
              placeholder="Choose an algorithm"
              value_key="id"
              on_change={fn v -> send(self(), {:algorithm_picked, v}) end}
            />
            <.input
              field={@modal_form[:key_id]}
              label="Key ID (stream server public key id)"
              autocomplete="off"
            />
            <div :if={@modal_mode == :paste} id="paste-key-fields">
              <.input
                field={@modal_form[:public_key]}
                type="textarea"
                label="Public key (PEM)"
                required
                autocomplete="off"
              />
              <.input
                field={@modal_form[:private_key]}
                type="textarea"
                label="Private key (PEM)"
                required
                autocomplete="off"
              />
            </div>
            <p :if={@modal_mode == :generate} id="generate-key-note" class="text-sm opacity-70">
              A key pair will be generated server-side. The public key is shown once
              so it can be registered in the stream server admin portal; the private
              key is stored encrypted and never shown.
            </p>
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

        <.modal :if={@modal == :key_id and @modal_key} id="keyid-modal" title="Edit key id">
          <.form
            for={@modal_form}
            id="keyid-form"
            phx-submit="save-key-id"
            autocomplete="off"
            novalidate
          >
            <.input
              field={@modal_form[:key_id]}
              label="Key ID (stream server public key id)"
              autocomplete="off"
            />
            <p :for={msg <- lock_version_error(@modal_form)} class="text-sm text-error">
              {msg}
            </p>
            <div class="modal-action">
              <.button class="btn btn-primary" phx-disable-with="Saving...">Save</.button>
            </div>
          </.form>
        </.modal>

        <.modal :if={@modal == :reveal and @modal_key} id="reveal-key-modal" title="Public key">
          <p class="mb-2 text-sm opacity-70">
            {@modal_key.name} — register this public key in the stream server admin portal
          </p>
          <pre
            id="revealed-public-key"
            class="whitespace-pre-wrap break-all rounded-box bg-base-200 p-3 font-mono text-xs"
          >{@modal_key.public_key}</pre>
          <span id="revealed-public-key-value" class="hidden">{@modal_key.public_key}</span>
          <div class="modal-action">
            <button
              type="button"
              id="copy-public-key"
              onclick="navigator.clipboard.writeText(document.getElementById('revealed-public-key-value').textContent.trim())"
              class="btn btn-ghost btn-sm"
            >
              <.icon name="hero-document-duplicate" class="size-4" /> Copy
            </button>
            <.button id="close-reveal-key" phx-click="close-modal" class="btn btn-ghost">
              Close
            </.button>
          </div>
        </.modal>

        <.modal
          :if={@modal == :delete and @modal_key}
          id="delete-key-modal"
          title="Remove signing key"
        >
          <p id="delete-key-message">
            Remove {@modal_key.name}? Its stored private key will be wiped.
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
