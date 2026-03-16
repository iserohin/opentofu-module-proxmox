locals {
  # Full environment configuration is provided by the calling project
  env_config = var.env_config

  # Proxmox connection configuration
  proxmox        = local.env_config.proxmox
  proxmox_domain = regex("https?://[^.]+\\.([^:/]+)", local.proxmox.endpoint)[0]

  # VM configuration
  vm_common = try(local.env_config.vm_common, null)
  vms_raw   = try(local.env_config.vms, {})
  vms = (
    can(tomap(local.vms_raw))
    ? tomap(local.vms_raw)
    : { for v in local.vms_raw : v.name => v }
  )
  vm_image_datastore_id           = try(local.vm_common.image_datastore_id, "local")
  vm_cloud_image_default_file_name = "debian-13-generic-amd64.qcow2"
  vm_cloud_image_file_id = local.vm_common == null ? null : (
    try(local.vm_common.cloud_image_file_id, "") != ""
    ? local.vm_common.cloud_image_file_id
    : (
      try(local.vm_common.template_id, null) == null
      ? "${local.vm_image_datastore_id}:import/${try(local.vm_common.cloud_image_file_name, local.vm_cloud_image_default_file_name)}"
      : null
    )
  )
  # Cloud-image mode is manual only: use a pre-uploaded file_id (explicit or default).
  vm_use_cloud_image = local.vm_common != null && local.vm_cloud_image_file_id != null
  vm_use_template = local.vm_common != null && !local.vm_use_cloud_image && try(local.vm_common.template_id, null) != null

  # LXC configuration
  lxc_common = try(local.env_config.lxc_common, null)
  lxcs_raw   = try(local.env_config.lxcs, {})
  lxcs = (
    can(tomap(local.lxcs_raw))
    ? tomap(local.lxcs_raw)
    : { for c in local.lxcs_raw : c.name => c }
  )
}
