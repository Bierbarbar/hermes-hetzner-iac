# CLAUDE.md

Guidance for Claude Code in this repo.

## Project overview

IaC setup for a self-hosted **Hermes Agent** (Nous Research) on a dedicated
Hetzner Cloud VPS, built along common IaC conventions (Terraform + Ansible,
role-based, secrets in the vault).

**Stack:**
- **Infra:** Terraform (`hcloud` provider), dedicated Hetzner project
- **Config:** Ansible + dev-sec.io hardening collections
- **Agent:** Hermes Agent via Docker (`nousresearch/hermes-agent`)
- **LLM:** Nous Portal (OAuth), per-task multi-model routing
- **State:** Hetzner volume mounted at `/data`, Hermes home at `/data/hermes/state` (= container `/opt/data`)

## Common commands

```bash
# Install Ansible collections
cd ansible && ansible-galaxy collection install -r requirements.yml

# Terraform
cd terraform && terraform init && terraform plan && terraform apply

# Full deployment
cd ansible && ansible-playbook playbooks/site.yml

# A single role (via tags)
ansible-playbook playbooks/site.yml --tags hermes
ansible-playbook playbooks/site.yml --tags hardening

# Dry run with diff
ansible-playbook playbooks/site.yml --check --diff

# Edit the vault
ansible-vault edit inventories/production/group_vars/all/vault.yml
```

## Key design decisions

- **SSH deliberately open** (`terraform/firewall.tf`, `0.0.0.0/0` + `::/0`), NOT
  pinned to an admin IP → no self-lockout when your IP changes. Secured instead
  by key-only auth + `devsec.hardening.ssh_hardening` + a Fail2ban sshd jail
  (`roles/base`).
- **No inbound port for Hermes**: messaging via long-polling (egress only), the
  dashboard binds to `127.0.0.1` only → reached via an SSH tunnel.
- **Provider = Nous Portal, OAuth instead of API key** → no LLM key in `.env`.
  The OAuth token lives persistently in `state/auth.json`.
- **NEVER set `ANTHROPIC_API_KEY` in the env** — otherwise the (Phase 2) Claude
  Code would use the API instead of the Max subscription.
- **Model config lives in `group_vars/all/vars.yml`** (`hermes_model`,
  `hermes_auxiliary`, `hermes_fallback_providers`), rendered to
  `state/config.yaml` by `roles/hermes/templates/config.yaml.j2`.

## Directory layout on the server

```
/data/hermes/
├── docker-compose.yml      # rendered by Ansible
└── state/                  # = container /opt/data (volume, persistent)
    ├── config.yaml         # rendered by Ansible (non-secret)
    ├── .env                # rendered by Ansible (secrets, WITHOUT LLM key)
    ├── auth.json           # Nous Portal OAuth (created interactively)
    └── ...                 # memory, skills, conversation history
```

## Open points / not verified

- `hermes_image` tag/digest not yet pinned (`vars.yml`, TODO).
- Verify exact model slugs (`gemini-3-flash`, `claude-haiku-4.5`, ...) against
  `docker exec -it hermes hermes model`.
- Verify the Telegram env variable name via `hermes config`, if used.
- **Phase 2 Claude Code**: `claude` is installed onto the volume by the `hermes`
  role (`/opt/data/.local/bin`); the OAuth login (Max subscription) is a one-time
  manual step. No custom image needed (the container user's HOME = `/opt/data`).
  Never set `ANTHROPIC_API_KEY`.
