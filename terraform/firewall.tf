# Firewall for Hermes.
#
# Design decision: SSH is DELIBERATELY open from everywhere (0.0.0.0/0 + ::/0),
# NOT pinned to an admin IP. Reason: with a changing local IP, IP pinning would
# cause a self-lockout (lesson learned from the mail server setup).
# SSH is secured instead by:
#   - key-only auth + devsec.hardening.ssh_hardening (Ansible)
#   - Fail2ban sshd jail (Ansible, roles/base)
#
# Hermes itself needs NO inbound port: Telegram/Discord run via long-polling
# (egress only), the dashboard binds only to 127.0.0.1 and is reached via an
# SSH tunnel. Egress is unrestricted on the Hetzner FW without "out" rules —
# this lets Hermes reach Nous Portal and the like.
resource "hcloud_firewall" "hermes" {
  name = "${var.server_name}-firewall"

  # SSH – open, secured via key + hardening + Fail2ban
  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = ["0.0.0.0/0", "::/0"]
  }

  # ICMP (v4): debugging / MTU path discovery
  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = ["0.0.0.0/0"]
  }

  # ICMPv6: MUST be open for IPv6 (Neighbor Discovery / PMTUD)
  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = ["::/0"]
  }

  labels = {
    role = "hermes"
  }
}
