# Tasks

## 1. ca_local slot and inventory

- [x] 1.1 Add a `ca_local` group with exactly one host to `provision/hosts` (may co-locate with an existing slot) and verify `ansible all -i hosts --list-hosts` shows it
- [x] 1.2 Create `provision/group_vars/ca_local.yml` with `app_name: ca_local`, no `app_service`, `app_home: /var/lib/ca_local`, and `app_directories` covering `csr/` and `issued/` — verify the users role skips polkit for it (`provision.yml --syntax-check` plus review of the `app_service` condition in `roles/users`)
- [x] 1.3 Run `provision.yml` against the CA host and verify the `ca_local` user and `/var/lib/ca_local/` exist with no unit or polkit rule

## 2. Per-host key and CSR generation (play 1)

- [x] 2.1 Rework `roles/certs` tasks so each TLS-terminating host runs `openssl_privatekey` (ECC secp256r1, `0600`, `root:ssl-cert 0640` under `/etc/ssl/private/`) and `openssl_csr` locally — verify a run leaves each key only on its own host and nothing under the old shared-key layout
- [x] 2.2 Set each host's CSR SAN to `DNS:localhost,IP:127.0.0.1,IP:{{ host }}` (media CSRs only for `media_cert_hosts` slots, service CSRs for `service_cert_hosts`) and fetch `.csr` files to `provision/certs/csr/` on the control node — verify each fetched CSR's SAN lists only its own host via `openssl req -in ... -text`
- [x] 2.3 Update `roles/certs/defaults/main.yml`: add `ca_not_after` (~10y absolute), CSR/issued dir paths, and CA filenames; keep `service_cert_not_after` and the media/service host lists — verify defaults render for all plays

## 3. CA bootstrap and signing (play 2)

- [x] 3.1 Add a play on `hosts: ca_local` asserting `groups['ca_local'] | length == 1`, then create `ca_local.key` (0600 `ca_local`) and a self-signed `CA:TRUE` root pinned by `ca_not_after` — all as `become_user: ca_local` — verify `openssl x509 -text` shows `CA:TRUE` and the key exists only under `/var/lib/ca_local/`
- [x] 3.2 Push fetched CSRs to `/var/lib/ca_local/csr/` and sign each with `x509_certificate` `provider: ownca` as `ca_local` into `/var/lib/ca_local/issued/` (media leaves `+12d`, service leaves `service_cert_not_after`) — verify each issued cert's issuer is the `ca_local` root and validity matches its cadence
- [x] 3.3 Fetch signed certs and `ca_local.crt` back to `provision/certs/issued/` and regenerate `media.sha256` from the signed media cert — verify the file matches `openssl x509 -outform DER | sha256sum` on the fetched cert

## 4. Distribution and trust (play 3)

- [x] 4.1 Push each host's signed leaf to `/etc/ssl/certs/` (media only to `media_cert_hosts` hosts, service to `service_cert_hosts` hosts) and keep the stale-material removal semantics keyed on `ansible_host` — verify no host holds another host's key or cert
- [x] 4.2 Install `ca_local.crt` on every managed host via `/usr/local/share/ca-certificates/` + `update-ca-certificates` — verify `trust list | grep` (or `openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt <leaf>`) succeeds on each host
- [x] 4.3 Verify env files and nginx site need no path changes (`server.crt`/`server.key`/`media.*` filenames unchanged) and run `ansible-playbook -i hosts certs.yml --syntax-check` plus a full run end-to-end

## 5. README and docs

- [x] 5.1 Rewrite the cert sections of `README.md`: CA bootstrap, per-host leaf model, one-time `ca_local.crt` user import replacing per-port exceptions — verify the documented commands run as written
- [x] 5.2 Rewrite renewal docs into three procedures (media + `cert_hash`, service leaves, CA via `ca_not_after`) and update the migration note — verify each procedure's steps match the playbook behavior
- [x] 5.3 Update `AGENTS.md` cert rows/gotchas (two-certs-two-cadences becomes CA + leaves; trust-store note) and verify no stale self-signed references remain

## Workflow follow-up

- Archive the change after review requirements are satisfied.
