# Tasks

## 1. PhoneCall country becomes optional ISO-or-nothing

- [x] 1.1 Add a migration rebuilding `phone_calls` with `country` nullable (create `phone_calls_new`, copy rows, drop, rename, re-add the `called_at` index — same pattern as `20261202100000_add_country_to_phone_calls.exs`); verify `dotenv -e .env.test mix test` passes migrations cleanly
- [x] 1.2 In `PhoneCall` drop `default: "us"`, remove `:country` from `validate_required`, and add `validate_inclusion(:country, Countries.codes())`; update `phone_calls_test` so the no-country case asserts `country: nil`, the explicit-country case still stores `"de"`, and a new case asserts an unsupported code (including `"any"`) fails validation
- [x] 1.3 In `PhoneCalls.connection_info_keys/2` map `phone_call.country || "any"` into each key's `country_code`; update the `connection_credentials` keys assertions in `phone_calls_test` to expect `"any"`

## 2. SharedLink country setting

- [x] 2.1 Add a migration `alter table(:shared_links) do add :country, :string end`; verify `dotenv -e .env.test mix test` migrates cleanly
- [x] 2.2 Add `field :country, :string` to `SharedLink`, cast `:country` in `changeset/3` and `generate_changeset/3`, and add `validate_inclusion(:country, Countries.codes())`; add schema/fixture-level tests that nil and `"de"` store and `"any"`/invalid codes are rejected
- [x] 2.3 Change `link_country/1` in `SharedLinks.ConnectionCredentials` to `shared_link.country || "any"` and rewrite the seam comment; update `shared_links/connection_credentials_test` and `shared_link_public_controller_test` so the expected `country_code` in keys is `"any"`, plus one case asserting a stored link country flows through to `country_code`

## 3. Integration check

- [x] 3.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues
