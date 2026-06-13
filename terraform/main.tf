terraform {
  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.49"
    }
  }
  required_version = ">= 1.5"
}

provider "hcloud" {
  token = var.hcloud_token
}

# SSH Key. trimspace() strips the trailing newline, otherwise the hcloud
# provider complains with "Provider produced inconsistent result after apply".
resource "hcloud_ssh_key" "hermes" {
  name       = "${var.server_name}-key"
  public_key = trimspace(file(var.ssh_public_key_path))
}

# Cloud-init: mount the volume idempotently + Python for Ansible.
# IMPORTANT: mkfs only when the volume has no filesystem yet — otherwise the
# Hermes state (memory, skills, history) is lost.
locals {
  cloud_init = <<-EOT
    #cloud-config
    package_update: true
    packages:
      - python3
      - python3-pip
      - lsb-release
    runcmd:
      - mkdir -p /data
      - |
        set -euo pipefail
        VOLUME=""
        # The glob can be empty on first boot when the volume is not yet
        # attached. if-form instead of an &&-chain so set -e does not abort.
        for candidate in /dev/disk/by-id/scsi-0HC_Volume_*; do
          if [ -b "$candidate" ]; then
            VOLUME="$candidate"
            break
          fi
        done
        if [ -z "$VOLUME" ]; then
          echo "cloud-init: no HC volume found, skipping mount."
          exit 0
        fi
        if ! blkid -o value -s TYPE "$VOLUME" >/dev/null 2>&1; then
          echo "cloud-init: volume $VOLUME is unformatted, formatting ext4."
          mkfs.ext4 -F "$VOLUME"
        else
          echo "cloud-init: volume $VOLUME already has a filesystem — do NOT reformat."
        fi
        if ! grep -q "^$VOLUME " /etc/fstab; then
          echo "$VOLUME /data ext4 discard,nofail,defaults 0 0" >> /etc/fstab
        fi
        mount -a
      - mkdir -p /data/hermes/state
  EOT
}

# Server
resource "hcloud_server" "hermes" {
  name         = var.server_name
  server_type  = var.server_type
  image        = var.server_image
  location     = var.server_location
  ssh_keys     = [hcloud_ssh_key.hermes.id]
  firewall_ids = [hcloud_firewall.hermes.id]
  user_data    = local.cloud_init

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  labels = {
    role = "hermes"
  }
}

# Attach the volume. automount=false because cloud-init handles the mount to
# /data (otherwise Hetzner auto-mounts to /mnt/HC_Volume_<id>).
resource "hcloud_volume_attachment" "hermes" {
  volume_id = hcloud_volume.hermesdata.id
  server_id = hcloud_server.hermes.id
  automount = false
}
