# Restore runbook (Hermes state from Restic)

How to recover the Hermes state (`/data/hermes/state`: memory, skills, history,
`auth.json`, config, SOUL.md) from the Restic backup. Pairs with the `backup`
role (see [`setup.md`](setup.md#backup-restic--hetzner-storage-box)).

## When you need this
- The data volume was lost, or the server was rebuilt from scratch.
- The state got corrupted and you want to roll back to last night's snapshot.

## Prerequisites on the target server
The restore needs the Restic environment in place: `/etc/restic/hermes.env`,
`/root/.config/rclone/rclone.conf`, and `/root/.restic-password`. On a **fresh**
server these don't exist yet — deploy the backup role first (it renders them from
the vault):

```bash
ansible-playbook playbooks/site.yml --tags backup
# requires vault_storagebox_password + vault_restic_password in the vault
```

> Without `vault_restic_password` the repo cannot be decrypted. Keep a copy in
> your password manager — it is NOT recoverable from anywhere else.

## Verify a backup is good (non-destructive — safe anytime)
Restores into a throwaway directory; never touches the live state:

```bash
source /etc/restic/hermes.env && export HOME=/root
restic snapshots
restic restore latest --target /tmp/restore-test
diff -q /data/hermes/state/config.yaml /tmp/restore-test/data/hermes/state/config.yaml
rm -rf /tmp/restore-test
```

## Real restore (overwrites the live state) — in this order
The safety net is step 2: move the current state aside *before* overwriting, so a
bad restore is reversible.

```bash
# 1. Stop the agent
docker compose -f /data/hermes/docker-compose.yml down

# 2. Move the current state aside (safety copy)
mv /data/hermes/state /data/hermes/state.broken

# 3. Restore. Snapshots store the absolute path /data/hermes/state,
#    so targeting / rebuilds it in place.
source /etc/restic/hermes.env && export HOME=/root
restic restore latest --target /

# 4. Fix ownership (container user uid:gid = 10000:10000)
chown -R 10000:10000 /data/hermes/state

# 5. Start + smoke test
docker compose -f /data/hermes/docker-compose.yml up -d
docker logs --tail 20 hermes
docker exec -it hermes hermes chat "say hi briefly"

# 6. Only once it's confirmed healthy: remove the safety copy
rm -rf /data/hermes/state.broken
```

## Notes
- Pick an older snapshot instead of `latest`: `restic snapshots` → copy the ID →
  `restic restore <id> --target /`.
- Inspect a snapshot without restoring: `restic ls latest | head`.
- If you'd rather not write directly to `/`, restore to `/tmp/restore` and
  `rsync -a /tmp/restore/data/hermes/state/ /data/hermes/state/` instead.
