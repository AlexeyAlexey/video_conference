# Design

## Context

`AdminPortal.StreamService.RestAPI` and `AdminPortal.SignalingServices.RestAPI`
build each `Req` request as

```elixir
[base_url: host, retry: false]
|> Keyword.merge(Application.get_env(:video_conference, :stream_service_rest_api, []))
# / :signaling_service_rest_api
|> Req.new()
```

The env merge already forwards arbitrary `Req` options, and `Req` forwards
`connect_options` down to Finch/Mint where `transport_opts` become `:ssl`
options. Remote services run `https://` with self-signed certs (README
"Certificates"), so `verify_peer` rejects them.

## Goals / Non-Goals

**Goals:**
- Outbound service REST calls succeed against self-signed certs in dev and prod.
- Zero code changes — config only.

**Non-Goals:**
- Per-host cert trust, hostname-relaxed but CA-verified setups, cert pinning
  (deferred; see workflow follow-up in tasks.md).
- Any change to `http://` hosts — `transport_opts` is ignored there.

## Decisions

- **`verify: :verify_none` over pinning** (`cacertfile`/`cacerts`): simplest for
  the current lab/self-signed deployments; pinning is the follow-up once the
  cert lifecycle is settled. **Alternatives:** `cacertfile` pin keeps peer
  authentication but needs the cert shipped with the release and `CA:TRUE` on
  it; a `verify_fun` fingerprint pin avoids the CA requirement but needs code.
- **Unconditional config blocks over an env toggle**: the user asked for the
  dev-config pattern in prod too — `config/prod.exs`, not `runtime.exs` +
  env var. A warning comment marks it as not for real production use.
- **One block per service key** (`:stream_service_rest_api`,
  `:signaling_service_rest_api`) rather than a shared helper: two lines,
  independent toggles, no new abstraction.

## Risks / Trade-offs

- `verify_none` accepts any cert → MITM can steal the `aak_`/`saak_` secrets
  sent in `X-API-Key`. → Accepted for trusted-network/lab deployments; warning
  comment in config + pinning follow-up before real production.
- Config applies to all outbound calls for that service key, not per registered
  app host. → Fine while all targets are self-signed; revisit if a
  publicly-certified host is registered.
