output "server_ipv4" {
  description = "IPv4 address of the Hermes server"
  value       = hcloud_server.hermes.ipv4_address
}

output "server_ipv6" {
  description = "IPv6 address of the Hermes server (host bit ::1 within the /64)"
  value       = cidrhost(hcloud_server.hermes.ipv6_network, 1)
}

output "volume_id" {
  description = "ID of the data volume"
  value       = hcloud_volume.hermesdata.id
}

output "ansible_inventory_hint" {
  description = "Entry for ansible/inventories/production/hosts.yml"
  value       = "ansible_host: ${hcloud_server.hermes.ipv4_address}"
}

output "ssh_command" {
  description = "SSH login"
  value       = "ssh root@${hcloud_server.hermes.ipv4_address}"
}

output "dashboard_tunnel_hint" {
  description = "SSH tunnel to the Hermes dashboard (binds only to 127.0.0.1 on the server side)"
  value       = "ssh -N -L 8765:127.0.0.1:8765 root@${hcloud_server.hermes.ipv4_address}  # then open http://localhost:8765"
}
