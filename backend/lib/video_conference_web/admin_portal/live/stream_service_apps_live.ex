defmodule VideoConferenceWeb.AdminPortal.StreamServiceAppsLive do
  use VideoConferenceWeb, :live_view

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Stream Service Apps",
       modal: nil,
       modal_app: nil,
       modal_form: nil
     )}
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, assign(socket, :apps, StreamService.list_apps())}
  end

  def handle_event("open-add-modal", _params, socket) do
    {:noreply,
     assign(socket,
       modal: :add,
       modal_app: nil,
       modal_form: to_form(StreamService.change_app(%StreamServiceApp{}), as: :app)
     )}
  end

  def handle_event("validate-app", %{"app" => app_params}, socket) do
    changeset =
      %StreamServiceApp{}
      |> StreamService.change_app(app_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :modal_form, to_form(changeset, as: :app))}
  end

  def handle_event("save-app", %{"app" => app_params}, socket) do
    case StreamService.create_app(app_params) do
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
    app = StreamService.get_app!(id)

    {:noreply,
     assign(socket,
       modal: :rename,
       modal_app: app,
       modal_form: to_form(StreamServiceApp.name_changeset(app, %{}), as: :rename_app)
     )}
  end

  def handle_event("save-name", %{"rename_app" => %{"name" => name}}, socket) do
    case StreamService.rename_app(socket.assigns.modal_app, name) do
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

  def handle_event("edit-host", %{"id" => id}, socket) do
    app = StreamService.get_app!(id)

    {:noreply,
     assign(socket,
       modal: :edit_host,
       modal_app: app,
       modal_form: to_form(%{"host" => app.host}, as: :app_host)
     )}
  end

  def handle_event("save-host", %{"app_host" => %{"host" => host}}, socket) do
    case StreamService.edit_app_host(socket.assigns.modal_app, host) do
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

  def handle_event("delete-app", %{"id" => id}, socket) do
    {:noreply,
     assign(socket,
       modal: :delete,
       modal_app: StreamService.get_app!(id),
       modal_form: nil
     )}
  end

  def handle_event("confirm-delete", _params, socket) do
    case StreamService.delete_app(socket.assigns.modal_app) do
      {:ok, _app} ->
        {:noreply,
         socket
         |> put_flash(:info, "App removed")
         |> close_modal()
         |> assign_apps()}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "The app cannot be removed")
         |> close_modal()}
    end
  end

  def handle_event("close-modal", _params, socket) do
    {:noreply, close_modal(socket)}
  end

  defp close_modal(socket) do
    assign(socket, modal: nil, modal_app: nil, modal_form: nil)
  end

  defp assign_apps(socket) do
    assign(socket, :apps, StreamService.list_apps())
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
          Stream Service Apps
          <:subtitle>Remote stream service applications this portal calls as</:subtitle>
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
                <th>Host</th>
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
                <td class="text-right whitespace-nowrap">
                  <button
                    id={"delete-app-#{app.id}"}
                    type="button"
                    phx-click="delete-app"
                    phx-value-id={app.id}
                    class="btn btn-ghost btn-xs text-error"
                  >
                    Remove
                  </button>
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
              placeholder="Remote application UUID"
              autocomplete="off"
            />
            <.input field={@modal_form[:name]} label="Name" required autocomplete="off" />
            <.input
              field={@modal_form[:host]}
              label="Host"
              required
              placeholder="https://stream.example.com"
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

        <.modal :if={@modal == :delete and @modal_app} id="delete-app-modal" title="Remove app">
          <p id="delete-app-message">
            Remove {@modal_app.name}? Its API keys will be deleted and their secrets
            wiped.
          </p>
          <div class="modal-action">
            <.button
              id="confirm-delete-app"
              phx-click="confirm-delete"
              class="btn btn-error"
              phx-disable-with="Removing..."
            >
              Remove
            </.button>
            <.button id="cancel-delete-app" phx-click="close-modal" class="btn btn-ghost">
              Cancel
            </.button>
          </div>
        </.modal>
      </div>
    </Layouts.admin>
    """
  end
end
