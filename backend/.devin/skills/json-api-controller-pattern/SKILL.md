---
name: json-api-controller-pattern
description: Standard layout for JSON API controllers across all portals in this app — a thin controller plus three sibling modules that own separate responsibilities (ThingJSON for response formatting, ThingValidations for request-param validation, ThingErrorJSON for the errors contract and HTTP status mapping). Use whenever adding a new JSON endpoint or editing an existing controller in StreamServerAdminPortal, SignalingServerAdminPortal, or the main app's :api scopes.
---

# JSON API controller pattern (cross-portal)

> **Reference implementation:**
> `lib/video_conference_web/stream_server_admin_portal/controllers/connection_info_controller.ex`
> with `connection_info_json.ex`, `connection_info_validations.ex`,
> `connection_info_error_json.ex`. `public_keys_controller.ex` +
> `public_keys_json.ex` + `public_keys_error_json.ex` show the same
> shape for a multi-action resource controller.
>
> **Scope:** every JSON API endpoint, in any portal
> (`StreamServerAdminPortal`, `SignalingServerAdminPortal`) and in the
> main app's `:api` scopes. Apply this pattern when **adding** a
> controller and when **editing** an existing one — migrate edited
> controllers to this shape rather than growing a divergent style.

## The four pieces

For a resource `thing`, the endpoint lives in four sibling files under
the portal's `controllers/` directory, all in the same namespace:

| File | Module | Owns |
|------|--------|------|
| `thing_controller.ex`   | `...ThingController`   | orchestration only: auth checks, calling context + helpers, `render`/`error` |
| `thing_json.ex`         | `...ThingJSON`         | response formatting — one public function per render template |
| `thing_validations.ex`  | `...ThingValidations`  | structural request-param validation (`validate/1`) |
| `thing_error_json.ex`   | `...ThingErrorJSON`    | the `%{errors: %{detail: ...}}` body + error→HTTP-status mapping |

A controller does **not** need all three siblings — drop
`*Validations` when no params need structural checks, but never inline
response shaping or error rendering into the controller.

## Controller — orchestration only

Each action is a `with` (or `case`) pipeline whose steps return
`{:ok, value}` / `:ok` / `{:error, term}`. The `else` clause does one
thing: hand the error term to `error/2`.

```elixir
defmodule VideoConferenceWeb.SomePortal.ThingController do
  use VideoConferenceWeb, :controller

  alias VideoConference.SomePortal.Things

  alias VideoConferenceWeb.SomePortal.{
    ThingErrorJSON,
    ThingValidations
  }

  def show(conn, params) do
    with {:ok, app} <- Things.authenticated_thing(conn.assigns[:api_credential]),
         :ok <- ThingValidations.validate(params),
         {:ok, thing} <- Things.get_thing(application_id: app.id, params: params) do
      render(conn, :show, thing: thing)
    else
      {:error, :unprocessable_entity, codes} -> error(conn, {:unprocessable_entity, codes})
      {:error, status} -> error(conn, status)
    end
  end

  defp error(conn, error) do
    conn
    |> put_status(ThingErrorJSON.status(error))
    |> put_view(json: ThingErrorJSON)
    |> render(:error, error: error)
  end
end
```

Rules for the controller:

- **No response shaping** — never `json(conn, %{...})` a hand-built map
  and never pick struct fields; that is `*JSON`'s job. Success is
  always `render(conn, :template, assigns)`.
- **No literal statuses in `else`** — the `error/2` helper asks
  `*ErrorJSON.status/1` for the status, so every status lives in one
  place. `else` may *re-tag* an error (e.g. wrap codes into
  `{:unprocessable_entity, codes}`) before passing it on.
- **Missing-params clauses** — add a second function clause that
  delegates to a `missing_params/1` helper or straight to
  `error(conn, :bad_request)` (see `PublicKeysController.get/2`),
  rather than `nil`-checking inside the main clause.
- **Params stay raw** — pass `params` (or `params["key"]`) into the
  validations module and the context; the controller does not cast or
  normalize beyond pattern matching.
- Auth: in admin portals the `ApiKeyAuth` plug has already set
  `conn.assigns.api_credential`; the *controller* authorizes via
  `Context.authenticated_*/1` or a credential-tuple match (see the
  `stream-server-admin-api-auth` skill). In the main app, `:api`
  scopes already put the phone on `@current_scope`.

## `*JSON` — response model

One public function **per render template name**, taking the assigns
map and returning plain JSON-encodable data. Private helpers shape
individual entries; field selection and key naming live here and
nowhere else.

```elixir
defmodule VideoConferenceWeb.SomePortal.ThingJSON do
  def show(%{thing: thing}), do: entry(thing)
  def index(%{things: things}), do: Enum.map(things, &entry/1)

  defp entry(%Thing{} = thing) do
    %{id: thing.id, name: thing.name}
    |> Map.merge(Map.take(thing, [:optional_field]))  # conditional keys
  end
end
```

The render call `render(conn, :show, thing: thing)` invokes
`ThingJSON.show(%{thing: thing})` — the function name **is** the
template atom. Returning a bare list is fine (`Enum.map` result) when
the contract is a top-level JSON array.

## `*Validations` — request params

One public `validate/1` per action (or per body shape). Returns `:ok`
or `{:error, term}` where the term is whatever `*ErrorJSON.status/1`
should map — usually a status atom or a named atom like
`:invalid_keys`.

```elixir
defmodule VideoConferenceWeb.SomePortal.ThingValidations do
  @max_keys 4

  def validate(%{"keys" => keys}) when is_list(keys) do
    if length(keys) in 1..@max_keys and Enum.all?(keys, &entry?/1),
      do: :ok,
      else: {:error, :bad_request}
  end

  def validate(_params), do: {:error, :bad_request}

  defp entry?(%{"key" => _key, "country_code" => _cc}), do: true
  defp entry?(_entry), do: false
end
```

Scope limit: **structural** checks only — presence, types, list
sizes, key sets. Value semantics ("is this key unique in the DB?", "is
this code resolvable?") belong to the context, which returns its own
`{:error, ...}` tuples through the same `else` clause.

## `*ErrorJSON` — errors contract + status table

Two public functions:

- `error/1` — the render function, takes `%{error: error}` and returns
  the body. Every body is `%{errors: %{detail: ...}}`, optionally with
  extra keys alongside `detail`.
- `status/1` — the single source of truth mapping each error term to
  an HTTP status atom/integer. Ends with a pass-through
  `def status(status), do: status` clause so plain status atoms work.

```elixir
defmodule VideoConferenceWeb.SomePortal.ThingErrorJSON do
  # Structured error: {status, payload} renders payload-specific detail
  def error(%{error: {:unprocessable_entity, country_codes}}) do
    %{errors: %{detail: "No stream server available",
                country_codes: country_codes}}
  end

  # Ecto.Changeset: per-field messages joined into detail (see
  # PublicKeysErrorJSON for the traverse_errors + translate_error code)
  def error(%{error: %Ecto.Changeset{} = changeset}) do
    %{errors: %{detail: format_changeset(changeset)}}
  end

  # Fallback: status atom -> reason phrase
  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status({status, _payload}), do: status
  def status(:invalid_keys), do: :bad_request
  def status(%Ecto.Changeset{} = cs) do
    if constraint_error?(cs), do: :unprocessable_entity, else: :bad_request
  end
  def status(status), do: status
end
```

Contexts should return `{:error, :status_atom}` (or named atoms the
error module maps, like `:invalid_public_key_id`) so callers never
hand-roll bodies. Domain errors that need payload in the body travel
as `{:error, {status, payload}}` / `{:error, status, payload}` tuples
re-tagged in the controller `else`.

## Response/error contract summary

- Success: whatever `*JSON` returns — object or array, fields chosen
  by the model module.
- Failure: `{"errors": {"detail": "..."}}` plus optional extra keys;
  status comes from `*ErrorJSON.status/1`, detail defaults to
  `Plug.Conn.Status.reason_phrase/1`.
- 401 from `ApiKeyAuth` happens **before** the controller — document
  it in the action's `@doc` but don't re-implement it.

## Checklist for a new endpoint

1. Route in the portal router's `[:api, ...]` scope (paths inside a
   forwarded portal router are stripped — `/api/...`, not
   `/portal-name/api/...`).
2. `ThingValidations` if the action takes a body/params beyond simple
   pattern matching.
3. `ThingJSON` with a public function per render template.
4. `ThingErrorJSON` with `error/1` clauses for every structured error
   and `status/1` for every error term the context can return.
5. Thin controller: `with` pipeline → `render`/`error/2`; `@doc` on
   each action documenting params, response shape, and statuses.
6. Controller test asserting the exact JSON body and each error
   status (see `connection_info_controller_test.exs` and
   `public_keys_controller_test.exs`).
