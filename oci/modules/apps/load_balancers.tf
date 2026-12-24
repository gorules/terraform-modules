locals {
  # One load balancer per app. HTTPS with a certificate, plain HTTP without.
  services = {
    for name, app in { brms = var.brms, agent = var.agent } : name => {
      port                  = app.certificate != null || app.certificate_id != null ? 443 : 80
      certificate           = app.certificate
      certificate_id        = app.certificate_id
      domain                = app.domain
      dns_zone_id           = app.dns_zone_id
      internal              = app.lb_internal
      idle_timeout          = app.lb_idle_timeout
      max_mbps              = app.lb_max_mbps
      allowed_cidr_blocks   = app.allowed_cidr_blocks
    } if app != null
  }

  tls_services = { for name, service in local.services : name => service if service.certificate != null }

  # The controller never updates a certificate under the same Secret name.
  tls_secret_names = { for name, service in local.tls_services : name => "gorules-${name}-tls-${substr(sha256(service.certificate), 0, 8)}" }

  lb_ips = { for name, service in kubernetes_service_v1.main : name => try(service.status[0].load_balancer[0].ingress[0].ip, null) }

  annotation = "service.beta.kubernetes.io/oci-load-balancer"
}

resource "oci_core_network_security_group" "clients" {
  for_each = local.services

  compartment_id = var.platform.compartment_id
  vcn_id         = var.platform.vcn_id
  display_name   = "${var.platform.name_prefix}-${each.key}-clients"
  freeform_tags  = var.platform.tags
}

resource "oci_core_network_security_group_security_rule" "clients" {
  for_each = merge([
    for name, service in local.services : {
      for cidr in toset(service.allowed_cidr_blocks) : "${name}-${cidr}" => { name = name, cidr = cidr, port = service.port }
    }
  ]...)

  network_security_group_id = oci_core_network_security_group.clients[each.value.name].id
  direction                 = "INGRESS"
  protocol                  = "6"
  source                    = each.value.cidr
  source_type               = "CIDR_BLOCK"

  tcp_options {
    destination_port_range {
      min = each.value.port
      max = each.value.port
    }
  }
}

# OCI cannot switch a load balancer between public and private, it needs a new one.
resource "terraform_data" "lb_internal" {
  for_each = local.services

  input = each.value.internal
}

# Tells the controller which certificate of OCI Certificates belongs to the port.
resource "kubernetes_config_map_v1" "certificate" {
  for_each = { for name, service in local.services : name => service if service.certificate_id != null }

  metadata {
    name      = "gorules-${each.key}-certificate"
    namespace = local.namespace
  }

  data = { "443" = jsonencode([each.value.certificate_id]) }

  lifecycle {
    create_before_destroy = true
  }
}

resource "kubernetes_service_v1" "main" {
  for_each = local.services

  metadata {
    name      = "gorules-${each.key}-lb"
    namespace = kubernetes_namespace_v1.main.metadata[0].name

    annotations = merge(
      {
        "oci.oraclecloud.com/load-balancer-type"            = "lb"
        "oci.oraclecloud.com/security-rule-management-mode" = "None"
        "oci.oraclecloud.com/oci-network-security-groups" = join(",", [
          var.platform.lb_nsg_id,
          oci_core_network_security_group.clients[each.key].id,
        ])
        "${local.annotation}-subnet1"                 = var.platform.lb_subnet_id
        "${local.annotation}-internal"                = tostring(each.value.internal)
        "${local.annotation}-shape"                   = "flexible"
        "${local.annotation}-shape-flex-min"          = "10"
        "${local.annotation}-shape-flex-max"          = tostring(each.value.max_mbps)
        "${local.annotation}-backend-protocol"        = "HTTP"
        "${local.annotation}-connection-idle-timeout" = tostring(each.value.idle_timeout)
      },
      each.value.certificate == null ? {} : {
        "${local.annotation}-tls-secret" = local.tls_secret_names[each.key]
      },
      each.value.certificate_id == null ? {} : {
        "oci-load-balancer.oraclecloud.com/tls-certificate-map" = kubernetes_config_map_v1.certificate[each.key].metadata[0].name
      },
      each.value.port != 443 ? {} : {
        "${local.annotation}-ssl-ports" = "443"
        "oci.oraclecloud.com/oci-load-balancer-listener-ssl-config" = jsonencode({
          CipherSuiteName = "oci-tls-12-13-ssl-cipher-suite-v3"
          Protocols       = ["TLSv1.2", "TLSv1.3"]
        })
      }
    )
  }

  spec {
    type     = "LoadBalancer"
    selector = local.selectors[each.key]

    port {
      name        = each.value.port == 443 ? "https" : "http"
      port        = each.value.port
      target_port = "http"
    }
  }

  wait_for_load_balancer = true

  lifecycle {
    replace_triggered_by = [terraform_data.lb_internal[each.key]]
  }

  depends_on = [
    kubernetes_secret_v1.tls,
    oci_core_network_security_group_security_rule.clients,
  ]
}

resource "oci_dns_rrset" "main" {
  for_each = { for name, service in local.services : name => service if service.dns_zone_id != null }

  zone_name_or_id = each.value.dns_zone_id
  domain          = each.value.domain
  rtype           = "A"

  items {
    domain = each.value.domain
    rtype  = "A"
    rdata  = local.lb_ips[each.key]
    ttl    = 60
  }
}
