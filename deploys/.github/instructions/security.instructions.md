---
description: "Use when handling secrets, credentials, keys, or TLS in this Ansible project. Covers ansible-vault for group_vars, file permissions on rendered env files and private keys, avoiding plaintext secrets in templates/tasks, and least-privilege service accounts. Trigger words: secret, vault, jwt_secret, secret_key_base, private key, password, token, permissions, mode, become, root, TLS, certificate."
name: "Security"
applyTo: ["group_vars/**", "**/templates/*.j2", "**/tasks/main.yml", "hosts", "certs/**"]
---

# Security Guidelines

This project deploys a videoconference stack over SSH and renders env files + systemd units on a remote host. Secrets and key material are the main risk. Follow these rules when touching variables, templates, tasks, or the inventory.

## Secrets: vars/vault indirection (ansible-vault)

Secrets use the **vars/vault indirection** pattern so variable names stay grep-able while values stay encrypted. Each secret group has a `group_vars/<group>/` directory with two auto-loaded files:

- `vars` — **plaintext**, defines every variable. Sensitive ones point at a vault var: `jwt_secret: "{{ vault_jwt_secret }}"`.
- `vault` — **encrypted** with `ansible-vault`. Holds real values under `vault_`-prefixed names: `vault_jwt_secret: <value>`.

Current layout:
- `group_vars/all/` → `vars` + `vault` (secrets: `jwt_secret`, `secret_key_base`)
- `group_vars/videoconference/` → `vars` + `vault` (secret: `telephone_switchboard_private_key`)
- `group_vars/stream_server.yml`, `group_vars/videoconference_frontend.yml` → plain files (no secrets)

**To add a new secret** (e.g. `db_password` for group `all`):
1. In `group_vars/all/vars`: `db_password: "{{ vault_db_password }}"`
2. In `group_vars/all/vault`: `vault_db_password: <value>`
3. `ansible-vault encrypt group_vars/all/vault`
4. Reference `db_password` (not `vault_db_password`) in playbooks/templates.

**Rules:**
- **Never write secret values in plaintext** — not in `vars`, `group_vars/*.yml`, `defaults/`, `tasks/`, or templates. Values belong only in a `vault` file.
- **Never commit** the vault password file (`.vault_pass`) or anything matching `ANSIBLE_VAULT_PASSWORD_FILE`.
- Public keys (e.g. `jwt_local_host_public_key`) are not secret and may stay in plaintext `vars`; private keys and signing secrets must be vaulted.
- **Run plays with the vault password available** (all vault files must decrypt):
  ```bash
  export ANSIBLE_VAULT_PASSWORD_FILE="$PWD/.vault_pass"
  ansible-playbook -i hosts site.yml
  # or interactively:
  ansible-playbook -i hosts site.yml --ask-vault-pass
  ```

## File permissions on rendered artifacts

- **Env files contain secrets** (`JWT_SECRET`, `SECRET_KEY_BASE`, `TELEPHONE_SWITCHBOARD_PRIVET_KEY`). They must NOT be world-readable. Set restrictive perms when templating:
  ```yaml
  - name: Creating app env file
    ansible.builtin.template:
      src: video_conference_env.j2
      dest: "{{ environment_dir }}/{{ environment_file }}"
      owner: root
      group: root
      mode: "0600"   # was '644' — env files hold secrets
  ```
- **Private key files** (`/home/certs/server.key`) must be `0600` and owned by the service user, not world-readable. The `certs` role currently leaves perms to the default — set them explicitly.
- **Certificates** (`server.crt`) are public and may be `0644`.
- Prefer `ansible.builtin.template` / `ansible.builtin.file` with explicit `owner`, `group`, and `mode` over relying on umask.

## Least privilege

- **Avoid `User=root`** in systemd units where possible. Run each service as a dedicated unprivileged user and grant it only the paths it needs. (Current units run as root — treat as debt.)
- **Scope `become: true`** to the specific tasks that need it (package installs, writing to `/etc`), not whole plays.
- **SSH access**: keep `ansible_user`/`ansible_host` in the inventory, not hardcoded in tasks. Prefer key-based auth; never store SSH passwords in the repo.

## Inventory & repo hygiene

- The `hosts` file contains the real public IP and SSH user. **Add a `.gitignore`** covering: `hosts`, `*.vault_pass`, `.vault_pass`, `group_vars/*.vault.yml` password files, and any local `ansible.cfg` overrides with credentials.
- **Never log secrets**: do not `debug: var=...` a secret, and avoid `no_log: false` on tasks that handle credentials. Use `no_log: true` where a task echoes sensitive values.
- **Self-signed certs** are fine for this internal stack, but keep the 12-day validity intentional and document renewal; do not silently extend to long-lived certs.

## When in doubt

- If a value looks like a secret (key, token, password, base64 blob used for signing), vault it and restrict file perms — even if the current code has it in plaintext.
- Prefer the secure default and flag the existing plaintext secrets for migration rather than copying the pattern.
