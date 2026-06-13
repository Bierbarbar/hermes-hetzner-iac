variable "hcloud_token" {
  description = "Hetzner Cloud API token (dedicated project for Hermes, separate from the mail server)"
  type        = string
  sensitive   = true
}

variable "server_name" {
  description = "Name of the Hermes server"
  type        = string
  default     = "hermes"
}

variable "server_type" {
  description = "Hetzner server type. cx23 (2 vCPU, 4 GB) is plenty for API-based inference. (cx22 does not exist in this account.)"
  type        = string
  default     = "cx23"
}

variable "server_location" {
  description = "Hetzner data center"
  type        = string
  default     = "nbg1"
}

variable "server_image" {
  description = "Server operating system"
  type        = string
  default     = "ubuntu-24.04"
}

variable "volume_size" {
  description = "Size of the data volume in GB (Hermes state: memory, skills, history)"
  type        = number
  default     = 10
}

variable "ssh_public_key_path" {
  description = "Path to the public SSH key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}
