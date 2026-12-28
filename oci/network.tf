locals {
  vcn_id            = local.create_vcn ? oci_core_vcn.main[0].id : var.vcn.id
  private_subnet_id = local.create_vcn ? oci_core_subnet.private[0].id : var.vcn.private_subnet_id
  lb_subnet_id      = local.create_vcn ? oci_core_subnet.lb[0].id : var.vcn.lb_subnet_id

  dns_label = substr(replace(local.name_prefix, "-", ""), 0, 15)
}

data "oci_core_services" "all" {
  filter {
    name   = "name"
    values = ["All .* Services In Oracle Services Network"]
    regex  = true
  }
}

resource "oci_core_vcn" "main" {
  count = local.create_vcn ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = local.name_prefix
  cidr_blocks    = [var.vcn.cidr]
  dns_label      = local.dns_label
  freeform_tags  = local.tags
}

resource "oci_core_internet_gateway" "main" {
  count = local.create_vcn && !var.vcn.internal ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = local.name_prefix
  freeform_tags  = local.tags
}

resource "oci_core_nat_gateway" "main" {
  count = local.create_vcn && var.vcn.nat_gateway ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = local.name_prefix
  freeform_tags  = local.tags
}

# Private path to Object Storage, Vault and the other Oracle services.
resource "oci_core_service_gateway" "main" {
  count = local.create_vcn ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = local.name_prefix
  freeform_tags  = local.tags

  services {
    service_id = data.oci_core_services.all.services[0].id
  }
}

resource "oci_core_route_table" "private" {
  count = local.create_vcn ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = "${local.name_prefix}-private"
  freeform_tags  = local.tags

  route_rules {
    destination       = data.oci_core_services.all.services[0].cidr_block
    destination_type  = "SERVICE_CIDR_BLOCK"
    network_entity_id = oci_core_service_gateway.main[0].id
  }

  dynamic "route_rules" {
    for_each = oci_core_nat_gateway.main
    content {
      destination       = "0.0.0.0/0"
      network_entity_id = route_rules.value.id
    }
  }

  dynamic "route_rules" {
    for_each = var.vcn.routes
    content {
      destination       = route_rules.key
      network_entity_id = route_rules.value
    }
  }
}

resource "oci_core_route_table" "lb" {
  count = local.create_vcn ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = "${local.name_prefix}-lb"
  freeform_tags  = local.tags

  dynamic "route_rules" {
    for_each = oci_core_internet_gateway.main
    content {
      destination       = "0.0.0.0/0"
      network_entity_id = route_rules.value.id
    }
  }

  dynamic "route_rules" {
    for_each = var.vcn.routes
    content {
      destination       = route_rules.key
      network_entity_id = route_rules.value
    }
  }
}

# Empty on purpose. All rules are in the network security groups.
resource "oci_core_security_list" "main" {
  count = local.create_vcn ? 1 : 0

  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.main[0].id
  display_name   = local.name_prefix
  freeform_tags  = local.tags
}

# Load balancers and the public Kubernetes API endpoint.
resource "oci_core_subnet" "lb" {
  count = local.create_vcn ? 1 : 0

  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.main[0].id
  display_name               = "${local.name_prefix}-lb"
  dns_label                  = "lb"
  cidr_block                 = cidrsubnet(var.vcn.cidr, 4, 0)
  prohibit_public_ip_on_vnic = var.vcn.internal
  route_table_id             = oci_core_route_table.lb[0].id
  security_list_ids          = [oci_core_security_list.main[0].id]
  freeform_tags              = local.tags
}

# Nodes, pods, the database and the private Kubernetes API endpoint.
resource "oci_core_subnet" "private" {
  count = local.create_vcn ? 1 : 0

  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.main[0].id
  display_name               = "${local.name_prefix}-private"
  dns_label                  = "private"
  cidr_block                 = cidrsubnet(var.vcn.cidr, 1, 1)
  prohibit_public_ip_on_vnic = true
  route_table_id             = oci_core_route_table.private[0].id
  security_list_ids          = [oci_core_security_list.main[0].id]
  freeform_tags              = local.tags
}
