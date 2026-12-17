defmodule VideoConferenceWeb.AdminPortal.SignalingServices.AppsLive do
  use VideoConferenceWeb, :live_view

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp
  alias VideoConferenceWeb.AdminPortal.SignalingServicesHelpers
  alias VideoConferenceWeb.DropdownComponent

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Signaling Service Apps",
       modal: nil,
       modal_app: nil,
       modal_form: nil
     )}
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, assign(socket, :apps, SignalingServices.list_apps())}
  end

  def handle_event("open-add-modal", _params, socket) do
    {:noreply,
     assign(socket,
       modal: :add,
       modal_app: nil,
       modal_form: to_form(SignalingServices.change_app(%SignalingServiceApp{}), as: :app)
     )}
  end

  def handle_event("validate-app", %{"app" => app_params}, socket) do
    changeset =
      %SignalingServiceApp{}
      |> SignalingServices.change_app(app_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app))}
  end

  def handle_event("save-app", %{"app" => app_params}, socket) do
    case SignalingServices.create_app(app_params) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App added")
         |> close_modal()
         |> assign_apps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app))}
    end
  end

  def handle_event("rename-app", %{"id" => id}, socket) do
    app = SignalingServices.get_app!(id)

    {:noreply,
     assign(socket,
       modal: :rename,
       modal_app: app,
       modal_form: to_form(SignalingServiceApp.name_changeset(app, %{}), as: :rename_app)
     )}
  end

  def handle_event("save-name", %{"rename_app" => %{"name" => name}}, socket) do
    case SignalingServices.rename_app(socket.assigns.modal_app, name) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App renamed")
         |> close_modal()
         |> assign_apps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :rename_app))}
    end
  end

  def handle_event("edit-description", %{"id" => id}, socket) do
    app = SignalingServices.get_app!(id)

    {:noreply,
     assign(socket,
       modal: :edit_description,
       modal_app: app,
       modal_form: to_form(%{"description" => app.description}, as: :app_description)
     )}
  end

  def handle_event(
        "save-description",
        %{"app_description" => %{"description" => description}},
        socket
      ) do
    case SignalingServices.edit_app_description(socket.assigns.modal_app, description) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App description updated")
         |> close_modal()
         |> assign_apps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app_description))}
    end
  end

  def handle_event("edit-host", %{"id" => id}, socket) do
    app = SignalingServices.get_app!(id)

    {:noreply,
     assign(socket,
       modal: :edit_host,
       modal_app: app,
       modal_form: to_form(%{"host" => app.host}, as: :app_host)
     )}
  end

  def handle_event("save-host", %{"app_host" => %{"host" => host}}, socket) do
    case SignalingServices.edit_app_host(socket.assigns.modal_app, host) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App host updated")
         |> close_modal()
         |> assign_apps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app_host))}
    end
  end

  def handle_event("mark-self", %{"id" => id}, socket) do
    case SignalingServices.mark_app_self(SignalingServices.get_app!(id)) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App marked as self")
         |> assign_apps()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, self_error(changeset))
         |> assign_apps()}
    end
  end

  def handle_event("unmark-self", %{"id" => id}, socket) do
    case SignalingServices.unmark_app_self(SignalingServices.get_app!(id)) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App unmarked as self")
         |> assign_apps()}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "The app could not be unmarked as self")
         |> assign_apps()}
    end
  end

  def handle_event("toggle-enabled", %{"id" => id, "enabled" => enabled}, socket) do
    result =
      if enabled == "true",
        do: SignalingServices.disable_app(id),
        else: SignalingServices.enable_app(id)

    case result do
      {:ok, _app} ->
        {:noreply, assign_apps(socket)}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "The app could not be updated")
         |> assign_apps()}
    end
  end

  def handle_event("close-modal", _params, socket) do
    {:noreply, close_modal(socket)}
  end

  def handle_info({:channel_name_picked, channel_name}, socket) do
    changeset =
      socket.assigns.modal_form.source
      |> Ecto.Changeset.put_change(:channel_name, channel_name)
      |> Map.update!(:errors, &Keyword.delete(&1, :channel_name))

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app))}
  end

  defp close_modal(socket) do
    assign(socket, modal: nil, modal_app: nil, modal_form: nil)
  end

  defp assign_apps(socket) do
    assign(socket, :apps, SignalingServices.list_apps())
  end

  defp lock_version_error(form) do
    for {:lock_version, {msg, _opts}} <- form.errors, do: msg
  end

  defp self_error(changeset) do
    case Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end) do
      %{self: [msg | _]} -> msg
      _ -> "The app could not be marked as self"
    end
  end

  defp description_long?(description) when is_binary(description),
    do: String.length(description) > 50

  defp description_long?(_description), do: false

  defp truncated_description(description) when is_binary(description),
    do: String.slice(description, 0, 50) <> "..."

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
          Signaling Service Apps
          <:subtitle>Remote signaling service applications this portal calls as</:subtitle>
          <:actions>
            <.button
              id="add-app"
              phx-click="open-add-modal"
              class="btn btn-primary btn-sm"
            >
              Add app
            </.button>
          </:actions>
        </.header>

        <div class="overflow-x-auto">
          <table id="apps-table" class="table table-sm sm:table-md">
            <thead>
              <tr>
                <th>App ID</th>
                <th>Name</th>
                <th>Channel</th>
                <th>Host</th>
                <th>Description</th>
                <th>Enabled</th>
                <th>Self</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={app <- @apps} id={"app-row-#{app.id}"}>
                <td id={"app-id-#{app.id}"} class="whitespace-nowrap">
                  <span class="font-mono text-xs">{app.id}</span>
                  <span id={"app-id-value-#{app.id}"} class="hidden">
                    {app.id}
                  </span>
                  <button
                    type="button"
                    id={"copy-app-id-#{app.id}"}
                    onclick={"navigator.clipboard.writeText(document.getElementById('app-id-value-#{app.id}').textContent.trim())"}
                    class="btn btn-ghost btn-xs"
                    title="Copy App ID"
                  >
                    <.icon name="hero-document-duplicate" class="size-4" />
                  </button>
                </td>
                <td class="whitespace-nowrap">
                  {app.name}
                  <button
                    type="button"
                    id={"rename-app-#{app.id}"}
                    phx-click="rename-app"
                    phx-value-id={app.id}
                    class="btn btn-ghost btn-xs btn-square"
                    title="Rename app"
                  >
                    <.icon name="hero-pencil" class="size-3.5" />
                  </button>
                </td>
                <td id={"app-channel-#{app.id}"} class="whitespace-nowrap">
                  {SignalingServicesHelpers.channel_name_label(app.channel_name)}
                </td>
                <td class="whitespace-nowrap break-all">
                  {app.host}
                  <button
                    type="button"
                    id={"edit-host-#{app.id}"}
                    phx-click="edit-host"
                    phx-value-id={app.id}
                    class="btn btn-ghost btn-xs btn-square"
                    title="Edit host"
                  >
                    <.icon name="hero-pencil" class="size-3.5" />
                  </button>
                </td>
                <td class="max-w-64">
                  <div class="flex items-start gap-1">
                    <div class="min-w-0 flex-1">
                      <button
                        :if={description_long?(app.description)}
                        type="button"
                        id={"app-description-#{app.id}"}
                        phx-click={
                          JS.toggle_class("hidden",
                            to: "#app-description-short-#{app.id}"
                          )
                          |> JS.toggle_class("hidden",
                            to: "#app-description-full-#{app.id}"
                          )
                        }
                        class="w-full cursor-pointer text-left"
                        title="Show the full description"
                      >
                        <span
                          id={"app-description-short-#{app.id}"}
                          class="break-all"
                        >
                          {truncated_description(app.description)}
                        </span>
                        <span
                          id={"app-description-full-#{app.id}"}
                          class="hidden whitespace-pre-wrap break-all"
                        >
                          {app.description}
                        </span>
                      </button>
                      <span
                        :if={not description_long?(app.description)}
                        class="break-all"
                      >
                        {app.description}
                      </span>
                    </div>
                    <button
                      type="button"
                      id={"edit-description-#{app.id}"}
                      phx-click="edit-description"
                      phx-value-id={app.id}
                      class="btn btn-ghost btn-xs btn-square"
                      title="Edit description"
                    >
                      <.icon name="hero-pencil" class="size-3.5" />
                    </button>
                  </div>
                </td>
                <td id={"enabled-cell-#{app.id}"}>
                  <input
                    type="checkbox"
                    id={"enabled-app-#{app.id}"}
                    phx-click="toggle-enabled"
                    phx-value-id={app.id}
                    phx-value-enabled={to_string(app.enabled)}
                    checked={app.enabled}
                    class="checkbox checkbox-sm"
                    title="Toggle enabled"
                  />
                </td>
                <td id={"self-cell-#{app.id}"} class="whitespace-nowrap">
                  <span
                    :if={app.self}
                    id={"self-marker-#{app.id}"}
                    class="badge badge-primary badge-sm"
                  >
                    self
                  </span>
                  <button
                    :if={app.self}
                    id={"unmark-self-#{app.id}"}
                    type="button"
                    phx-click="unmark-self"
                    phx-value-id={app.id}
                    class="btn btn-ghost btn-xs"
                  >
                    Unmark
                  </button>
                  <button
                    :if={!app.self}
                    id={"mark-self-#{app.id}"}
                    type="button"
                    phx-click="mark-self"
                    phx-value-id={app.id}
                    class="btn btn-ghost btn-xs"
                    title="Mark as this deployment"
                  >
                    Mark self
                  </button>
                </td>
                <td class="text-right whitespace-nowrap">
                  <div id={"app-actions-#{app.id}"} class="inline-block">
                    <button
                      type="button"
                      id={"app-actions-button-#{app.id}"}
                      popovertarget={"app-actions-menu-#{app.id}"}
                      style={"anchor-name:--app-actions-#{app.id}"}
                      class="btn btn-ghost btn-xs btn-square"
                      title="App actions"
                    >
                      <.icon name="hero-ellipsis-vertical" class="size-4" />
                    </button>
                    <ul
                      popover
                      id={"app-actions-menu-#{app.id}"}
                      style={
                        "position-anchor:--app-actions-#{app.id}; position-try-fallbacks: flip-block"
                      }
                      class="dropdown dropdown-end menu w-28 rounded-box border border-base-300 bg-base-100 p-2 shadow"
                    >
                      <li>
                        <button
                          type="button"
                          id={"api-keys-app-#{app.id}"}
                          phx-click={
                            JS.navigate(
                              "/admin/signaling-service/apps/api-keys?app_id=#{app.id}"
                            )
                          }
                          popovertarget={"app-actions-menu-#{app.id}"}
                          popovertargetaction="hide"
                        >
                          API Keys
                        </button>
                      </li>
                    </ul>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <.modal :if={@modal == :add} id="add-app-modal" title="Add app">
          <.form
            for={@modal_form}
            id="app-form"
            phx-change="validate-app"
            phx-submit="save-app"
            class="space-y-2"
            autocomplete="off"
            novalidate
          >
            <.input
              field={@modal_form[:id]}
              label="App ID"
              required
              placeholder="Remote application id"
              autocomplete="off"
            />
            <.input field={@modal_form[:name]} label="Name" required autocomplete="off" />
            <.live_component
              module={DropdownComponent}
              id="channel-name"
              label="Channel"
              field={@modal_form[:channel_name]}
              options={SignalingServicesHelpers.channel_name_options()}
              placeholder="Choose a channel"
              on_change={
                fn channel_name ->
                  send(self(), {:channel_name_picked, channel_name})
                end
              }
            />
            <.input
              field={@modal_form[:host]}
              label="Host"
              required
              placeholder="https://signaling.example.com"
              autocomplete="off"
            />
            <.input
              field={@modal_form[:description]}
              type="textarea"
              label="Description"
              autocomplete="off"
            />
            <div class="modal-action">
              <.button class="btn btn-primary" phx-disable-with="Saving...">Save</.button>
            </div>
          </.form>
        </.modal>

        <.modal :if={@modal == :rename and @modal_app} id="rename-app-modal" title="Rename app">
          <.form
            for={@modal_form}
            id="rename-app-form"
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

        <.modal
          :if={@modal == :edit_description and @modal_app}
          id="edit-description-modal"
          title="Edit description"
        >
          <.form
            for={@modal_form}
            id="edit-description-form"
            phx-submit="save-description"
            autocomplete="off"
            novalidate
          >
            <.input
              field={@modal_form[:description]}
              type="textarea"
              label="Description"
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

        <.modal :if={@modal == :edit_host and @modal_app} id="edit-host-modal" title="Edit host">
          <.form
            for={@modal_form}
            id="edit-host-form"
            phx-submit="save-host"
            autocomplete="off"
            novalidate
          >
            <.input field={@modal_form[:host]} label="Host" required autocomplete="off" />
            <p :for={msg <- lock_version_error(@modal_form)} class="text-sm text-error">
              {msg}
            </p>
            <div class="modal-action">
              <.button class="btn btn-primary" phx-disable-with="Saving...">Save</.button>
            </div>
          </.form>
        </.modal>
      </div>
    </Layouts.admin>
    """
  end
end
