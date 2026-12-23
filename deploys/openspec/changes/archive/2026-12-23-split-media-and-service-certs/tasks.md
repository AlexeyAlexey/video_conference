# Tasks

## 1. Certs role — generation

- [x] 1.1 In `provision/roles/certs/tasks/main.yml`, add a generation block for the media cert (`openssl_privatekey` ECC secp256r1 → `openssl_csr` → `x509_certificate`, all `delegate_to: localhost` + `run_once: true`): `media.key`, `media.csr`, `media.crt` under `certs_local_dir`, `selfsigned_not_after: "+12d"`, SAN `DNS:localhost,IP:127.0.0.1,IP:<stream host>` (map-extract `host` over the `stream_server` group only); verify `ansible-playbook -i hosts certs.yml --syntax-check` passes
- [x] 1.2 Change the existing server-cert CSR SAN to cover only the `backend`, `signaling_server`, and `frontend` hosts, and switch `selfsigned_not_after` to a new `service_cert_not_after` absolute-time default in `roles/certs/defaults/main.yml` (e.g. `20280101000000Z`); verify `--syntax-check` passes and the defaults file parses
- [x] 1.3 Add a `command: openssl x509 -in {{ certs_local_dir }}/media.crt -outform DER | sha256sum` task (delegate_to localhost, run_once) that writes the hex hash to `{{ certs_local_dir }}/media.sha256`; verify after a run that `cat provision/certs/media.sha256` equals `openssl x509 -in provision/certs/media.crt -outform DER | sha256sum | cut -d' ' -f1`

## 2. Certs role — distribution and slot vars

- [x] 2.1 Split `media_cert_hosts` in `roles/certs/defaults/main.yml` into `media_cert_hosts: [stream_server]` and `service_cert_hosts: [backend, signaling_server, frontend]`; turn the two distribution tasks into two cert+key pairs (`media.*` for media hosts, `server.*` for service hosts), same `root:ssl-cert` 0644/0640 modes; verify `--syntax-check` passes
- [x] 2.2 Add `state: absent` tasks so `server.key`/`server.crt` under `/etc/ssl/{private,certs}` are removed on the `stream_server` host and `media.key`/`media.crt` on the service hosts; verify paths/conditions match the host lists from 2.1
- [x] 2.3 Point `ssl_key_path`/`ssl_cert_path` in `provision/group_vars/stream_server.yml` at `/etc/ssl/private/media.key` and `/etc/ssl/certs/media.crt`; verify `ansible-playbook -i hosts stream_server.yml --syntax-check` passes

## 3. Scripts and docs

- [x] 3.1 Remove `scripts/refresh_stream_cert_hash.sh` — `cert_hash` is now set manually in the admin portal from `media.sha256`; verify no references to the script remain in `README.md`/`AGENTS.md`
- [x] 3.2 Update `README.md`: registration step becomes `cat provision/certs/media.sha256`; the renewal section splits into the media procedure (certs.yml → set `cert_hash` in the admin portal → restart `stream_server` only) and the service procedure (bump `service_cert_not_after` → certs.yml → restart `backend` + `signaling_server`, reload nginx); verify every documented command matches the new file names
- [x] 3.3 Update `AGENTS.md`: certs-role row, `media_cert_hosts`/`service_cert_hosts` convention, and the renewal/signaling-restart gotchas; verify no remaining reference implies one shared cert or a signaling restart on media rotation

## 4. Rollout and verification

- [ ] 4.1 Run `ansible-playbook -i hosts certs.yml` against the fleet; verify via ssh that the stream host holds `media.{key,crt}` and no `server.key`, and each service host holds `server.{key,crt}` and no `media.*`, all `root:ssl-cert`
- [ ] 4.2 Set the stream server's `cert_hash` in the admin portal to `cat provision/certs/media.sha256`, restart `stream_server`/`backend`/`signaling_server`, reload nginx; verify a WebTransport client connects (cert hash matches) and `https://<frontend-ip>:8443` plus `wss://<signaling-ip>:4001` present the new 365-day cert
