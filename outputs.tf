output "vm_dns_records" {
  description = "DNS A-record data for VMs (hostname/FQDN and IPv4 address, derived from env_config)"
  value = {
    for name, vm in local.vms :
    name => {
      name = vm.name
      fqdn = (
        can(try(vm.dns.domain, null)) || can(try(local.vm_common.dns.domain, null)) || can(try(local.proxmox.dns.domain, null))
        ? "${vm.name}.${coalesce(
          try(vm.dns.domain, null),
          try(local.vm_common.dns.domain, null),
          try(local.proxmox.dns.domain, null)
        )}"
        : vm.name
      )
      ip = coalesce(
        # Явно заданный ip_address
        try([for net in vm.net : net if try(net.ip_address, null) != null][0].ip_address, null),
        # Либо ip в формате CIDR/без маски, если это не dhcp
        try(
          [for net in vm.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip,
          null
        )
      )
      type = "A"
    }
    # Берём только те ВМ, для которых реально есть статический IP
    if length(try(vm.net, [])) > 0 && (
      try([for net in vm.net : net if try(net.ip_address, null) != null][0].ip_address, null) != null ||
      try(
        [for net in vm.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip,
        null
      ) != null
    )
  }
}

output "lxc_dns_records" {
  description = "DNS A-record data for LXC containers (hostname/FQDN and IPv4 address, derived from env_config)"
  value = {
    for name, c in local.lxcs :
    name => {
      name = c.name
      fqdn = (
        can(try(c.dns.domain, null)) || can(try(local.lxc_common.dns.domain, null)) || can(try(local.proxmox.dns.domain, null))
        ? "${c.name}.${coalesce(
          try(c.dns.domain, null),
          try(local.lxc_common.dns.domain, null),
          try(local.proxmox.dns.domain, null)
        )}"
        : c.name
      )
      ip = coalesce(
        try([for net in c.net : net if try(net.ip_address, null) != null][0].ip_address, null),
        try(
          [for net in c.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip,
          null
        )
      )
      type = "A"
    }
    if length(try(c.net, [])) > 0 && (
      try([for net in c.net : net if try(net.ip_address, null) != null][0].ip_address, null) != null ||
      try(
        [for net in c.net : net if try(net.ip, null) != null && try(net.ip, null) != "dhcp"][0].ip,
        null
      ) != null
    )
  }
}

