# Setup guide

Step by step from an empty Hetzner account to a running Hermes agent, plus the
Phase 2 integration of Claude Code.

---

## 0. Prerequisites (local)

- `terraform` (>= 1.5), `ansible` (with `ansible-vault`), `git`
- An SSH keypair (default: `~/.ssh/id_ed25519` / `.pub`)
- A Hetzner Cloud account

---

## 1. Create a dedicated Hetzner project

For clean isolation (an API token used only by Hermes):

1. [Hetzner Cloud Console](https://console.hetzner.cloud) → **New project** → `hermes`
2. In the project: **Security → API Tokens → Generate** (Read & Write)
3. Note the token → it goes into `terraform.tfvars` next

> This gives Hermes its own API token; a compromised Hermes token cannot touch
> anything outside this project.

---

## 2. Infrastructure (Terraform)

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: hcloud_token = "<token from step 1>"

terraform init
terraform apply
```

Creates: a server (`cx23`, Ubuntu 24.04), a 10 GB data volume (ext4, mounted at
`/data`), and a firewall (SSH open, everything else closed).

> **Gotcha:** `cx22` no longer exists in many accounts — Hetzner revised the CX
> line, and `cx23` is the smallest current variant. Check available types up
> front via the API (`/v1/server_types`) if `apply` complains.

Grab the IP:

```bash
terraform output server_ipv4
```

→ set it under `ansible_host:` in `ansible/inventories/production/hosts.yml`.

---

## 3. Secrets / Vault (optional)

Nous Portal authenticates via **OAuth**, not an API key — so for basic operation
you need **no** vault secret. Create one only if you use messaging (e.g.
Telegram):

```bash
cd ../ansible
cp inventories/production/group_vars/all/vault.yml.example \
   inventories/production/group_vars/all/vault.yml
# edit vault.yml (Telegram token), then:
echo "$(openssl rand -base64 32)" > .vault_pass && chmod 600 .vault_pass
ansible-vault encrypt inventories/production/group_vars/all/vault.yml
```

The playbook runs without a vault too (the `.env` template then renders empty).
If you don't create `.vault_pass`, remove `vault_password_file` from
`ansible.cfg` or create an empty vault.

---

## 4. Deployment (Ansible)

```bash
ansible-galaxy collection install -r requirements.yml
ansible-playbook playbooks/site.yml
```

Role order: `base` (packages, swap, Fail2ban SSH jail, state dirs) →
`ssh_hardening` → `os_hardening` → `docker` → `hermes` (compose + config.yaml +
.env, then `docker compose up`).

Dry run first: `ansible-playbook playbooks/site.yml --check --diff`

---

## 5. Connect Nous Portal (one-time, interactive)

```bash
ssh root@<server-ip>
docker exec -it hermes hermes setup --portal
```

Follow the OAuth/device-code flow. The token lands in
`/data/hermes/state/auth.json` (persistent on the volume). Then:

```bash
docker compose -f /data/hermes/docker-compose.yml restart
docker logs -f hermes
```

Test that the model responds:

```bash
docker exec -it hermes hermes chat "Say hi briefly."
```

> **Rule of thumb (from the Hermes docs):** establish a stable base first — if a
> plain chat doesn't work, do NOT stack more features/models on top.

---

## 6. Open the dashboard (SSH tunnel)

The dashboard binds to `127.0.0.1` only on the server side:

```bash
ssh -N -L 8765:127.0.0.1:8765 root@<server-ip>
# then locally: http://localhost:8765
```

---

## 7. Adjust models

The model strategy lives in
`ansible/inventories/production/group_vars/all/vars.yml`:

- `hermes_model` — main model (reasoning, **≥64k context required**)
- `hermes_auxiliary.*` — model per auxiliary task (compression, web_extract, vision, approval)
- `hermes_fallback_providers` — automatic error fallback (429/5xx/auth)

After a change:

```bash
ansible-playbook playbooks/site.yml --tags hermes
```

Cross-check the available model slugs on the server:

```bash
docker exec -it hermes hermes model
```

### Three mechanisms (don't confuse them)

1. **fallback_providers** — resilience: only on errors, then back to the primary.
2. **auxiliary slots** — "best model per task type" (manually assigned).
3. **Pareto Code Router** (OpenRouter/code only) — true automatic "cheapest model
   above a quality threshold". Not available directly via Nous Portal; if needed,
   point an auxiliary slot at an OpenRouter key with `extra_body.plugins`.

---

## Provider background: why Nous Portal (and not OpenRouter / Claude Max)?

- **Nous Portal** routes internally through OpenRouter but bills via a **Nous
  subscription** → it supports the makers of Hermes. Chosen for that reason.
- **OpenRouter** (pay-per-token) would often be a bit cheaper under variable
  load, but doesn't support Nous. Always available as an alternative/second key.
- **Claude Max directly in Hermes** brings no advantage since Anthropic's change
  on **2026-04-04**: third-party apps no longer draw from the Max quota, only
  from separately purchased "extra usage credits" (plus an open bug,
  NousResearch/hermes-agent#15080). So Max is NOT used as a Hermes provider —
  it's used for Claude Code (Phase 2).

---

## Phase 2: Claude Code as a coding tool (on the Max flat rate)

**Goal:** the Hermes brain stays on Nous Portal; the actual **coding** is
delegated to **Claude Code**, running on your **Claude Max subscription**. Claude
Code is Anthropic's first-party tool, so it uses your included Max quota (instead
of the pricier API/extra credits). This spares the Nous budget at the most
token-expensive point.

**Approach: volume install instead of a custom image.** The container user has
`HOME=/opt/data` (the volume), and the official image already has
`/opt/data/.local/bin` on its PATH. Tools installed there therefore survive every
`docker pull`/recreate — no custom image, the official image stays freely
upgradeable. The `hermes` role installs `claude` (and `himalaya`) idempotently
onto the volume via `npm`/script.

### What the role does automatically
- Install `claude` into `/opt/data/.local/bin` (npm, only if not already present)
- Set PATH in the agent user's `.bashrc`/`.profile`
- Keep credentials persistent: `~/.claude` = `/opt/data/.claude` (on the volume)

### One-time manual steps (interactive, on the server)
1. **OAuth login** via the Max subscription:
   ```bash
   docker exec -it -u 10000 hermes claude   # browser/device flow, Max account
   ```
   Verify: `/opt/data/.claude/.credentials.json` contains `claudeAiOauth`
   + `subscriptionType` (→ runs on Max, not the API).
2. **Critical safeguard:** make sure **`ANTHROPIC_API_KEY` is NOT set** (neither
   in `.env` nor in the container env). Otherwise Claude Code uses the API
   instead of Max → unwanted costs.
3. **Test:** `docker exec -it -u 10000 hermes claude -p "say hi briefly"`.

Integration: Hermes uses its official bundled `claude-code` skill, which calls
`claude -p` (print mode) — no custom code needed.

---

## Backup (Restic → Hetzner Storage Box)

The valuable state (memory, skills, history, `auth.json`, config, SOUL.md) lives
entirely on the Hetzner volume `/data`. **Important:** Hetzner's native
snapshots/backups do **NOT** cover attached volumes — Restic is the only real
backup. The `backup` role handles this:

- Installs `restic` + `rclone`, transport via **rclone (sftp)** to a Hetzner
  Storage Box (sub-account, password auth — no SSH key needed)
- systemd timer (daily 03:00 + random delay), `forget --prune` (7d/4w/6m) +
  `restic check` per run

**Activation:**

1. In the Storage Box management, create a **dedicated sub-account** for Hermes
   (its own directory, separate from other backups).
2. Set in `vars.yml`: `backup_storagebox_host` (`uXXXXXX.your-storagebox.de`) and
   `backup_storagebox_user` (`uXXXXXX-sub1`).
3. Into the vault: `vault_storagebox_password` (sub-account login) **and**
   `vault_restic_password` (encrypts the repo itself — a long random password,
   **also store it in a password manager**, otherwise the backups are
   unrecoverable).
4. Roll out + first run:
   ```bash
   ansible-playbook playbooks/site.yml --tags backup
   ssh root@<server-ip> systemctl start hermes-restic-backup
   ssh root@<server-ip> 'source /etc/restic/hermes.env && HOME=/root restic snapshots'
   ```

> Rule of thumb: a backup only counts once you've tested the **restore**:
> `source /etc/restic/hermes.env && HOME=/root restic restore latest --target /tmp/restore-test`
