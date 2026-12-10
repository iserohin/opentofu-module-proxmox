# Cloud-init snippets per VM (optional, supports vm_common default and per-VM override)
resource "proxmox_virtual_environment_file" "vm_cloud_init" {
  for_each = {
    for name, vm in local.vms :
    name => vm
    if coalesce(try(vm.cloud_init_snippet, null), try(local.vm_common.cloud_init_snippet, null), "") != ""
  }

  content_type = "snippets"
  datastore_id = local.vm_image_datastore_id
  node_name    = coalesce(try(each.value.node_name, null), try(local.vm_common.node_name, null), try(local.proxmox.node_name, null))

  source_raw {
    data = join("\n", concat(
      ["#cloud-config"],
      ["hostname: ${split(".", each.value.name)[0]}"],
      ["fqdn: ${each.value.name}"],
      ["manage_etc_hosts: true"],
      [trimprefix(coalesce(try(each.value.cloud_init_snippet, null), try(local.vm_common.cloud_init_snippet, null)), "#cloud-config\n")],
    ))
    file_name = "${each.key}-cloud-init.yaml"
  }
}

# QEMU/KVM VMs from template (clone)
resource "proxmox_virtual_environment_vm" "vm" {
  for_each = {
    for name, vm in local.vms :
    name => vm
    if local.vm_use_template
  }

  name        = each.value.name
  node_name   = coalesce(try(each.value.node_name, null), try(local.vm_common.node_name, null), try(local.proxmox.node_name, null))
  description = coalesce(try(each.value.notes, null), try(each.value.description, null), "QEMU/KVM VM cloned from template (OpenTofu)")
  vm_id       = try(each.value.vm_id, try(each.value.id, null))
  pool_id     = try(each.value.pool_id, try(local.vm_common.pool_id, try(local.proxmox.pool_id, null)))
  tags        = try(each.value.tags, try(local.vm_common.tags, try(local.proxmox.tags, null)))

  agent { enabled = true }
  clone {
    vm_id = coalesce(try(each.value.template_id, null), local.vm_common.template_id)
    full  = true
  }
  scsi_hardware = "virtio-scsi-single"
  cpu {
    cores = coalesce(try(each.value.cpu_cores, null), try(local.vm_common.cpu_cores, null), try(local.proxmox.cpu_cores, null))
    type  = "host"
  }
  memory { dedicated = coalesce(try(each.value.memory_mb, null), try(local.vm_common.memory_mb, null), try(local.proxmox.memory_mb, null)) }
  dynamic "network_device" {
    for_each = [for net in each.value.net : {
      bridge      = net.bridge
      mac_address = try(net.mac_address, null)
      model       = coalesce(try(net.model, null), "virtio")
      mtu         = try(net.mtu, null)
      vlan_id     = try(net.vlan_id, null)
    }]
    content {
      bridge      = network_device.value.bridge
      mac_address = try(network_device.value.mac_address, null)
      model       = coalesce(try(network_device.value.model, null), "virtio")
      mtu         = try(network_device.value.mtu, null)
      vlan_id     = try(network_device.value.vlan_id, null)
    }
  }
  operating_system { type = "l26" }
  boot_order = ["scsi0"]
  on_boot    = coalesce(try(each.value.on_boot, null), try(local.vm_common.on_boot, null), try(local.proxmox.on_boot, null))
  initialization {
    datastore_id      = coalesce(try(each.value.datastore_id, null), try(local.vm_common.datastore_id, null), try(local.proxmox.datastore_id, null))
    user_data_file_id = try(proxmox_virtual_environment_file.vm_cloud_init[each.key].id, null)
    dns {
      domain  = try(each.value.dns.domain, try(local.vm_common.dns.domain, try(local.proxmox.dns.domain, null)))
      servers = try(each.value.dns.servers, try(local.vm_common.dns.servers, try(local.proxmox.dns.servers, ["1.1.1.1", "1.0.0.1"])))
    }
    ip_config {
      ipv4 {
        address = coalesce(
          try([for net in each.value.net : net if try(net.ip_address, null) != null][0].ip_address, null),
          try([for net in each.value.net : net if try(net.ip, null) == "dhcp"][0].ip, null),
          try(
            can(regex("/", [for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip))
            ? [for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip
            : "${[for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip}/${try([for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].mask, 24)}",
            null
          ),
          "dhcp"
        )
        gateway = try(
          [for net in each.value.net : net if try(net.gateway, null) != null][0].gateway,
          try(each.value.gateway, null)
        )
      }
    }
    user_account {
      username = coalesce(try(each.value.username, null), try(local.vm_common.username, null), try(local.proxmox.username, null))
      keys     = try(each.value.keys, try(local.vm_common.keys, try(local.proxmox.keys, null)))
    }
  }
  # cloud-init runs on first boot only: a changed snippet must not recreate
  # existing VMs (user_data_file_id is ForceNew in bpg/proxmox, and a replaced
  # snippet file makes it unknown during plan). New VMs still get the new one.
  lifecycle {
    ignore_changes = [initialization[0].user_data_file_id]
  }
}

# QEMU/KVM VMs from cloud image (no template; image downloaded from URL)
resource "proxmox_virtual_environment_vm" "vm_cloud" {
  for_each = {
    for name, vm in local.vms :
    name => vm
    if local.vm_use_cloud_image
  }

  name        = each.value.name
  node_name   = coalesce(try(each.value.node_name, null), try(local.vm_common.node_name, null), try(local.proxmox.node_name, null))
  description = coalesce(try(each.value.notes, null), try(each.value.description, null), "QEMU/KVM VM from cloud image (OpenTofu)")
  vm_id       = try(each.value.vm_id, try(each.value.id, null))
  pool_id     = try(each.value.pool_id, try(local.vm_common.pool_id, try(local.proxmox.pool_id, null)))
  tags        = try(each.value.tags, try(local.vm_common.tags, try(local.proxmox.tags, null)))

  agent { enabled = true }
  # Use VirtIO SCSI single so iothread on scsi0 is valid and fast
  scsi_hardware = "virtio-scsi-single"
  cpu {
    cores = coalesce(try(each.value.cpu_cores, null), try(local.vm_common.cpu_cores, null), try(local.proxmox.cpu_cores, null))
    type  = "host"
  }
  memory { dedicated = coalesce(try(each.value.memory_mb, null), try(local.vm_common.memory_mb, null), try(local.proxmox.memory_mb, null)) }
  dynamic "network_device" {
    for_each = [for net in each.value.net : {
      bridge      = net.bridge
      mac_address = try(net.mac_address, null)
      model       = coalesce(try(net.model, null), "virtio")
      mtu         = try(net.mtu, null)
      vlan_id     = try(net.vlan_id, null)
    }]
    content {
      bridge      = network_device.value.bridge
      mac_address = try(network_device.value.mac_address, null)
      model       = coalesce(try(network_device.value.model, null), "virtio")
      mtu         = try(network_device.value.mtu, null)
      vlan_id     = try(network_device.value.vlan_id, null)
    }
  }
  operating_system { type = "l26" }
  # boot from the imported system disk
  boot_order = ["scsi0"]
  on_boot    = coalesce(try(each.value.on_boot, null), try(local.vm_common.on_boot, null), try(local.proxmox.on_boot, null))

  disk {
    datastore_id = coalesce(try(each.value.datastore_id, null), try(local.vm_common.datastore_id, null), try(local.proxmox.datastore_id, null))
    import_from = coalesce(
      try(each.value.cloud_image_file_id, null),
      local.vm_cloud_image_file_id
    )
    interface = "scsi0"
    iothread  = true
    discard   = "on"
    size      = coalesce(try(each.value.disk_size_gb, null), try(local.vm_common.disk_size_gb, null), 32)
  }

  initialization {
    datastore_id      = coalesce(try(each.value.datastore_id, null), try(local.vm_common.datastore_id, null), try(local.proxmox.datastore_id, null))
    user_data_file_id = try(proxmox_virtual_environment_file.vm_cloud_init[each.key].id, null)
    dns {
      domain  = try(each.value.dns.domain, try(local.vm_common.dns.domain, try(local.proxmox.dns.domain, null)))
      servers = try(each.value.dns.servers, try(local.vm_common.dns.servers, try(local.proxmox.dns.servers, ["1.1.1.1", "1.0.0.1"])))
    }
    ip_config {
      ipv4 {
        address = coalesce(
          try([for net in each.value.net : net if try(net.ip_address, null) != null][0].ip_address, null),
          try([for net in each.value.net : net if try(net.ip, null) == "dhcp"][0].ip, null),
          try(
            can(regex("/", [for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip))
            ? [for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip
            : "${[for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip}/${try([for net in each.value.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].mask, 24)}",
            null
          ),
          "dhcp"
        )
        gateway = try(
          [for net in each.value.net : net if try(net.gateway, null) != null][0].gateway,
          try(each.value.gateway, null)
        )
      }
    }
    user_account {
      username = coalesce(try(each.value.username, null), try(local.vm_common.username, null), try(local.proxmox.username, null), "debian")
      keys     = try(each.value.keys, try(local.vm_common.keys, try(local.proxmox.keys, null)))
    }
  }
  # cloud-init runs on first boot only: a changed snippet must not recreate
  # existing VMs (user_data_file_id is ForceNew in bpg/proxmox, and a replaced
  # snippet file makes it unknown during plan). New VMs still get the new one.
  lifecycle {
    ignore_changes = [initialization[0].user_data_file_id]
  }
}

# LXC containers
resource "proxmox_virtual_environment_container" "lxc" {
  for_each = local.lxcs

  description = coalesce(try(each.value.notes, null), try(each.value.description, null), "LXC container (OpenTofu)")
  node_name   = coalesce(try(each.value.node_name, null), try(local.lxc_common.node_name, null), try(local.proxmox.node_name, null))
  pool_id     = coalesce(try(each.value.pool_id, null), try(local.lxc_common.pool_id, null), try(local.proxmox.pool_id, null))
  tags        = try(each.value.tags, try(local.lxc_common.tags, try(local.proxmox.tags, null)))
  vm_id       = try(each.value.vm_id, try(each.value.id, null))

  cpu {
    cores = coalesce(try(each.value.cpu_cores, null), try(local.lxc_common.cpu_cores, null), try(local.proxmox.cpu_cores, null))
  }
  memory {
    dedicated = coalesce(try(each.value.memory_mb, null), try(local.lxc_common.memory_mb, null), try(local.proxmox.memory_mb, null))
  }
  disk {
    datastore_id = coalesce(try(each.value.datastore_id, null), try(local.lxc_common.datastore_id, null), try(local.proxmox.datastore_id, null))
    size         = try(each.value.disk_size_gb, try(local.lxc_common.disk_size_gb, 10))
  }
  dynamic "network_interface" {
    for_each = [for net in each.value.net : {
      name        = try(net.name, null)
      bridge      = net.bridge
      mac_address = try(net.mac_address, null)
      mtu         = try(net.mtu, null)
      vlan_id     = try(net.vlan_id, null)
    }]
    content {
      name        = coalesce(try(network_interface.value.name, null), "eth${network_interface.key}")
      bridge      = network_interface.value.bridge
      mac_address = try(network_interface.value.mac_address, null)
      mtu         = try(network_interface.value.mtu, null)
      vlan_id     = try(network_interface.value.vlan_id, null)
    }
  }
  initialization {
    hostname = each.value.name
    dns {
      domain  = try(each.value.dns.domain, try(local.lxc_common.dns.domain, try(local.proxmox.dns.domain, null)))
      servers = try(each.value.dns.servers, try(local.lxc_common.dns.servers, try(local.proxmox.dns.servers, ["1.1.1.1", "1.0.0.1"])))
    }
    dynamic "ip_config" {
      # Один ip_config на каждый network_interface; адрес и шлюз берём из соответствующего элемента net.
      for_each = each.value.net != null ? [
        for idx, net in each.value.net : {
          index = idx
          address = coalesce(
            try(net.ip_address, null),
            try(net.ip, null),
            "dhcp"
          )
          gateway = try(net.gateway, null)
        }
      ] : []

      content {
        ipv4 {
          address = ip_config.value.address
          # gateway опционален: сначала берём gateway с конкретного интерфейса,
          # если он не задан — пробуем общий gateway контейнера, иначе оставляем null.
          gateway = ip_config.value.gateway != null ? ip_config.value.gateway : try(each.value.gateway, null)
        }
      }
    }
    user_account {
      keys = try(each.value.keys, try(local.lxc_common.keys, try(local.proxmox.keys, null)))
    }
  }
  operating_system {
    type             = "debian"
    template_file_id = coalesce(try(each.value.template_file_id, null), try(local.lxc_common.template_file_id, null))
  }
  unprivileged  = true
  start_on_boot = coalesce(try(each.value.on_boot, null), try(local.lxc_common.on_boot, null), try(local.proxmox.on_boot, null))

  dynamic "features" {
    for_each = coalesce(try(each.value.nesting, null), try(local.lxc_common.nesting, null), false) ? [1] : []
    content {
      nesting = true
    }
  }

  # Mount points (e.g. host bind mounts) are managed outside OpenTofu: bind mounts can only
  # be set by root@pam, and any diff on mount_point.volume forces container replacement.
  lifecycle {
    ignore_changes = [mount_point]
  }
}
