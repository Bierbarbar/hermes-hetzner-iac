# Hermes Agent on Hetzner — Infrastructure as Code

A reproducible IaC setup for a self-hosted [Hermes Agent](https://github.com/NousResearch/hermes-agent)
(Nous Research) on your own Hetzner Cloud VPS — **Terraform + Ansible +
dev-sec hardening + Docker**. No `curl | bash`: everything as code, properly
hardened, with its own mailbox, Telegram integration, and Restic backups.

> **This is a template.** Every personal value is a placeholder
> (`YOUR_SERVER_IP`, `you@example.com`, `uXXXXXX-sub1`, …). Fill in your own.
> Secrets belong in the Ansible Vault (encrypted) or in `terraform.tfvars` —
> both are excluded via `.gitignore` and must **never** be committed.

Detailed reference: [`CLAUDE.md`](CLAUDE.md) · step-by-step: [`docs/setup.md`](docs/setup.md).

## What you need

**Required**
- A Hetzner Cloud account + a **dedicated project** with an API token (isolation)
- Locally: `terraform` (≥1.5), `ansible` (with `ansible-vault`), an SSH keypair
- An LLM backend for the agent's brain — here **Nous Portal** (OAuth subscription);
  the provider is a config change, not a rewrite (see model strategy)

**Optional (per feature)**
- **Telegram bot** (messaging) → `vault_telegram_bot_token`
- **IMAP/SMTP mailbox** for a dedicated Hermes mailbox → `vault_hermes_mail_password`
- **Hetzner Storage Box** (off-site backup via Restic) → a dedicated sub-account
- **Claude Max** (Phase 2: Claude Code as a coding tool on the flat-rate plan)

## Stack

| Area | Implementation |
|---------|-----------|
| Infra | Terraform (`hetznercloud/hcloud`), dedicated Hetzner project |
| Config | Ansible + dev-sec.io hardening |
| Agent | Hermes Agent (Docker, `nousresearch/hermes-agent`) |
| LLM provider | **Nous Portal** (OAuth, per-task multi-model) |
| State | Hetzner volume at `/data/hermes/state` (memory, skills, history) |
| Backup | Restic → Hetzner Storage Box (rclone/sftp, systemd timer) |
| SSH | open (no IP-pinning), key-only + dev-sec ssh_hardening + Fail2ban |

## Quickstart

```bash
# 1. Terraform: server + volume + firewall (use a dedicated Hetzner project!)
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set hcloud_token
terraform init && terraform apply

# 2. Put the server IP into the Ansible inventory
terraform output server_ipv4
# → ansible/inventories/production/hosts.yml: set ansible_host

# 3. Secrets (optional: only for messaging/mail/backup — Nous uses OAuth, no key)
cd ../ansible
cp inventories/production/group_vars/all/vault.yml.example \
   inventories/production/group_vars/all/vault.yml
echo "$(openssl rand -base64 32)" > .vault_pass && chmod 600 .vault_pass
ansible-vault edit inventories/production/group_vars/all/vault.yml   # add secrets

# 4. Deploy
ansible-galaxy collection install -r requirements.yml
ansible-playbook playbooks/site.yml

# 5. Connect Nous Portal once via OAuth
ssh root@<server-ip>
docker exec -it hermes hermes setup --portal      # browser/device-code flow
docker compose -f /data/hermes/docker-compose.yml restart
```

## Model strategy (short)

All through a single Nous subscription, configured in
`ansible/inventories/production/group_vars/all/vars.yml`:

- **Main model** (reasoning, tool loop): `deepseek/deepseek-v4-pro`
- **Error fallback** (on 429/5xx/auth): automatically to `anthropic/claude-sonnet-4.6`
- **Auxiliary tasks** (compression/web/vision): cheap `google/gemini-3-flash`

The brain is **swappable** — changing models is one line in `vars.yml` +
`ansible-playbook --tags hermes`. Background and trade-offs (OpenRouter vs. Nous
Portal vs. Claude Max) in [`docs/setup.md`](docs/setup.md).

## Backup

The `backup` role backs up the entire state (`/data/hermes/state`) with
**Restic** to a **Hetzner Storage Box** (transport via rclone/sftp, daily
systemd timer, retention 7d/4w/6m). Important: Hetzner's native snapshots do
**not** cover attached volumes — Restic is the only real backup. To enable:
create a sub-account, set `backup_storagebox_*` in `vars.yml`, and put
`vault_storagebox_password` + `vault_restic_password` in the vault. Details:
[`docs/setup.md`](docs/setup.md).

## Phase 2 (optional): Claude Code as a coding tool

The Hermes brain stays on Nous Portal; the actual **coding** is delegated to
**Claude Code**, running on a **Claude Max subscription** (first-party, covered
by the included quota instead of the pricier API). The `hermes` role installs
`claude` onto the volume; the OAuth login is a one-time manual step. **Never set
`ANTHROPIC_API_KEY`** — otherwise Claude Code uses the metered API instead of the
subscription. See [`docs/setup.md`](docs/setup.md).

## License

MIT — see [`LICENSE`](LICENSE).
