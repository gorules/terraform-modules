locals {
  nsgs = toset(concat(["api", "nodes", "pods", "lb"], local.create_database ? ["database"] : []))

  all_ips = "0.0.0.0/0"
  osn     = data.oci_core_services.all.services[0].cidr_block

  # nsg = where the rule sits, peer = another group, a CIDR block or the Oracle services.
  # icmp is path MTU discovery, which OKE needs.
  nsg_rules = merge(
    {
      api-in-nodes         = { nsg = "api", direction = "INGRESS", peer = "nodes", ports = [6443, 6443] }
      api-in-nodes-control = { nsg = "api", direction = "INGRESS", peer = "nodes", ports = [12250, 12250] }
      api-in-nodes-icmp    = { nsg = "api", direction = "INGRESS", peer = "nodes", icmp = true }
      api-in-pods          = { nsg = "api", direction = "INGRESS", peer = "pods", ports = [6443, 6443] }
      api-in-pods-control  = { nsg = "api", direction = "INGRESS", peer = "pods", ports = [12250, 12250] }
      api-out-nodes        = { nsg = "api", direction = "EGRESS", peer = "nodes" }
      api-out-pods         = { nsg = "api", direction = "EGRESS", peer = "pods" }
      api-out-services     = { nsg = "api", direction = "EGRESS", peer = local.osn, ports = [443, 443] }

      nodes-in-api       = { nsg = "nodes", direction = "INGRESS", peer = "api" }
      nodes-in-nodes     = { nsg = "nodes", direction = "INGRESS", peer = "nodes" }
      nodes-in-pods      = { nsg = "nodes", direction = "INGRESS", peer = "pods" }
      nodes-in-lb        = { nsg = "nodes", direction = "INGRESS", peer = "lb", ports = [30000, 32767] }
      nodes-in-lb-health = { nsg = "nodes", direction = "INGRESS", peer = "lb", ports = [10256, 10256] }
      nodes-in-icmp      = { nsg = "nodes", direction = "INGRESS", peer = local.all_ips, icmp = true }
      nodes-out          = { nsg = "nodes", direction = "EGRESS", peer = local.all_ips }

      pods-in-api   = { nsg = "pods", direction = "INGRESS", peer = "api" }
      pods-in-nodes = { nsg = "pods", direction = "INGRESS", peer = "nodes" }
      pods-in-pods  = { nsg = "pods", direction = "INGRESS", peer = "pods" }
      pods-in-icmp  = { nsg = "pods", direction = "INGRESS", peer = local.all_ips, icmp = true }
      pods-out      = { nsg = "pods", direction = "EGRESS", peer = local.all_ips }

      lb-out-nodes        = { nsg = "lb", direction = "EGRESS", peer = "nodes", ports = [30000, 32767] }
      lb-out-nodes-health = { nsg = "lb", direction = "EGRESS", peer = "nodes", ports = [10256, 10256] }
    },
    {
      for cidr in toset(var.cluster.api_allowed_cidr_blocks) :
      "api-in-${cidr}" => { nsg = "api", direction = "INGRESS", peer = cidr, ports = [6443, 6443] }
    },
    local.create_database ? {
      database-in-pods = { nsg = "database", direction = "INGRESS", peer = "pods", ports = [5432, 5432] }
    } : {}
  )
}

resource "oci_core_network_security_group" "main" {
  for_each = local.nsgs

  compartment_id = var.compartment_id
  vcn_id         = local.vcn_id
  display_name   = "${local.name_prefix}-${each.value}"
  freeform_tags  = local.tags
}

resource "oci_core_network_security_group_security_rule" "main" {
  for_each = local.nsg_rules

  network_security_group_id = oci_core_network_security_group.main[each.value.nsg].id
  description               = each.key
  direction                 = each.value.direction
  protocol                  = try(each.value.icmp, false) ? "1" : try(each.value.ports, null) != null ? "6" : "all"

  source      = each.value.direction == "INGRESS" ? try(oci_core_network_security_group.main[each.value.peer].id, each.value.peer) : null
  source_type = each.value.direction == "INGRESS" ? (contains(local.nsgs, each.value.peer) ? "NETWORK_SECURITY_GROUP" : "CIDR_BLOCK") : null

  destination = each.value.direction == "EGRESS" ? try(oci_core_network_security_group.main[each.value.peer].id, each.value.peer) : null
  destination_type = each.value.direction == "EGRESS" ? (
    contains(local.nsgs, each.value.peer) ? "NETWORK_SECURITY_GROUP" :
    each.value.peer == local.osn ? "SERVICE_CIDR_BLOCK" : "CIDR_BLOCK"
  ) : null

  dynamic "tcp_options" {
    for_each = try(each.value.ports, null) != null ? [each.value.ports] : []
    content {
      destination_port_range {
        min = tcp_options.value[0]
        max = tcp_options.value[1]
      }
    }
  }

  dynamic "icmp_options" {
    for_each = try(each.value.icmp, false) ? [1] : []
    content {
      type = 3
      code = 4
    }
  }
}
