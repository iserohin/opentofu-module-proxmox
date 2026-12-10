locals {
  proxmox_nodes = concat(
    ["pve"],
    [for i in range(0, 100) : format("pve%02d", i)]
  )
}

provider "proxmox" {
  endpoint = local.proxmox.endpoint
  # API token is provided via the PROXMOX_VE_API_TOKEN environment variable or secrets
  insecure = try(local.proxmox.insecure, false)

  ssh {
    dynamic "node" {
      for_each = local.proxmox_nodes
      content {
        name    = node.value
        address = "${node.value}.${local.proxmox_domain}"
      }
    }
  }
}
