defmodule VideoConferenceWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use VideoConferenceWeb, :html

  alias VideoConferenceWeb.AdminPortal.AdminComponents

  alias VideoConferenceWeb.StreamServerAdminPortal.AdminComponents,
    as: StreamServerAdminComponents

  alias VideoConferenceWeb.SignalingServerAdminPortal.AdminComponents,
    as: SignalingServerAdminComponents

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8">
      <div class="flex-1">
        <a href="/" class="flex-1 flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="36" />
          <span class="text-sm font-semibold">v{Application.spec(:phoenix, :vsn)}</span>
        </a>
      </div>
      <div class="flex-none">
        <ul class="flex flex-column px-1 space-x-4 items-center">
          <li>
            <a href="https://phoenixframework.org/" class="btn btn-ghost">Website</a>
          </li>
          <li>
            <a href="https://github.com/phoenixframework/phoenix" class="btn btn-ghost">GitHub</a>
          </li>
          <li>
            <.theme_toggle />
          </li>
          <li>
            <a href="https://hexdocs.pm/phoenix/overview.html" class="btn btn-primary">
              Get Started <span aria-hidden="true">&rarr;</span>
            </a>
          </li>
        </ul>
      </div>
    </header>

    <main class="px-4 py-20 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-2xl space-y-4">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Renders the admin portal layout with a navigation bar and a left sidebar.

  The navigation bar always shows the portal brand and, when an admin is
  authenticated, an icon button that collapses/expands the sidebar. The
  sidebar, rendered only for authenticated admins, shows a link to the
  dashboard, the admin's email, a link to the settings page, and a log out
  button. The log out action is a plain form POST with `_method=delete`,
  so it works without JavaScript.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :admin_sidebar_collapsed, :boolean,
    default: false,
    doc: "whether the admin sidebar is collapsed"

  slot :inner_block, required: true

  def admin(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8 border-b border-base-300 gap-x-4">
      <div :if={@current_scope && @current_scope.admin} class="flex-none">
        <button
          id="admin-sidebar-toggle"
          type="button"
          phx-click="toggle_admin_sidebar"
          onclick="this.blur()"
          class="btn btn-ghost btn-sm [--btn-bg:transparent] [--btn-border:transparent] lg:hidden"
          aria-label="Toggle sidebar"
          aria-expanded={to_string(not @admin_sidebar_collapsed)}
        >
          <.icon name="hero-bars-3" class="size-5" />
        </button>
      </div>
      <div class="flex-1">
        <a href="/admin" class="text-sm font-semibold">Admin Panel</a>
      </div>
    </header>

    <div class="flex">
      <AdminComponents.admin_sidebar
        current_scope={@current_scope}
        collapsed={@admin_sidebar_collapsed}
      />

      <main class="min-w-0 flex-1 px-4 py-10 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-5xl space-y-4">
          {render_slot(@inner_block)}
        </div>
      </main>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Renders the stream server admin portal layout with a navigation bar and a
  left sidebar.

  The navigation bar always shows the portal brand and, when an admin is
  authenticated, an icon button that collapses/expands the sidebar. The
  sidebar, rendered only for authenticated admins, shows a link to the
  dashboard, the admin's email, a link to the settings page, and a log out
  button. The log out action is a plain form POST with `_method=delete`,
  so it works without JavaScript.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :admin_sidebar_collapsed, :boolean,
    default: false,
    doc: "whether the admin sidebar is collapsed"

  slot :inner_block, required: true

  def stream_server_admin(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8 border-b border-base-300 gap-x-4">
      <div :if={@current_scope && @current_scope.admin} class="flex-none">
        <button
          id="stream-server-admin-sidebar-toggle"
          type="button"
          phx-click="toggle_admin_sidebar"
          onclick="this.blur()"
          class="btn btn-ghost btn-sm [--btn-bg:transparent] [--btn-border:transparent] lg:hidden"
          aria-label="Toggle sidebar"
          aria-expanded={to_string(not @admin_sidebar_collapsed)}
        >
          <.icon name="hero-bars-3" class="size-5" />
        </button>
      </div>
      <div class="flex-1">
        <a href="/stream-server-admin" class="text-sm font-semibold">Stream Server Admin</a>
      </div>
    </header>

    <div class="flex">
      <StreamServerAdminComponents.admin_sidebar
        current_scope={@current_scope}
        collapsed={@admin_sidebar_collapsed}
      />

      <main class="min-w-0 flex-1 px-4 py-10 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-5xl space-y-4">
          {render_slot(@inner_block)}
        </div>
      </main>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Renders the signaling server admin portal layout with a navigation bar and
  a left sidebar.

  The navigation bar always shows the portal brand and, when an admin is
  authenticated, an icon button that collapses/expands the sidebar. The
  sidebar, rendered only for authenticated admins, shows a link to the
  dashboard, the admin's email, a link to the settings page, and a log out
  button. The log out action is a plain form POST with `_method=delete`,
  so it works without JavaScript.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :admin_sidebar_collapsed, :boolean,
    default: false,
    doc: "whether the admin sidebar is collapsed"

  slot :inner_block, required: true

  def signaling_server_admin(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8 border-b border-base-300 gap-x-4">
      <div :if={@current_scope && @current_scope.admin} class="flex-none">
        <button
          id="signaling-server-admin-sidebar-toggle"
          type="button"
          phx-click="toggle_admin_sidebar"
          onclick="this.blur()"
          class="btn btn-ghost btn-sm [--btn-bg:transparent] [--btn-border:transparent] lg:hidden"
          aria-label="Toggle sidebar"
          aria-expanded={to_string(not @admin_sidebar_collapsed)}
        >
          <.icon name="hero-bars-3" class="size-5" />
        </button>
      </div>
      <div class="flex-1">
        <a href="/signaling-server-admin" class="text-sm font-semibold">Signaling Server Admin</a>
      </div>
    </header>

    <div class="flex">
      <SignalingServerAdminComponents.admin_sidebar
        current_scope={@current_scope}
        collapsed={@admin_sidebar_collapsed}
      />

      <main class="min-w-0 flex-1 px-4 py-10 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-5xl space-y-4">
          {render_slot(@inner_block)}
        </div>
      </main>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        autohide={false}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        autohide={false}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
