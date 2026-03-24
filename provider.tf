provider "proxmox" {
  endpoint = local.proxmox.endpoint
  # API token is provided via the PROXMOX_VE_API_TOKEN environment variable or secrets
  insecure = try(local.proxmox.insecure, false)

  ssh {
    node {
      name    = "pve"
      address = "pve.${local.proxmox_domain}"
    }
    node {
      name    = "pve01"
      address = "pve01.${local.proxmox_domain}"
    }
    node {
      name    = "pve02"
      address = "pve02.${local.proxmox_domain}"
    }
    node {
      name    = "pve03"
      address = "pve03.${local.proxmox_domain}"
    }
  }
}
