# Data volume for the Hermes state (memory, skills, conversation history,
# config.yaml, auth.json). Separate from the server so the state survives a
# server rebuild and can be backed up via a Hetzner snapshot.
resource "hcloud_volume" "hermesdata" {
  name     = "${var.server_name}-data"
  size     = var.volume_size
  location = var.server_location
  format   = "ext4"

  labels = {
    role = "hermes"
  }
}
