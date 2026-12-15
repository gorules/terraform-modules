# One global load balancer for the services that have a domain and the attached Agents.

locals {
  # Every service with a domain gets a backend service, also a shared Agent.
  lb_services = {
    for name, config in { agent = var.agent, brms = var.brms } : name => {
      certificate_id            = config.certificate_id
      cidr_blocks               = config.allowed_cidr_blocks
    } if try(config.domain, null) != null
  }

  lb_hosts = merge(
    {
      for name, domain in local.lb_domains : name => {
        domain             = domain
        backend_service_id = google_compute_backend_service.main[name].id
        certificate_id     = local.lb_services[name].certificate_id
      }
    },
    var.attached_agents
  )
}

# Resources that others point at are created before they are destroyed, so a removed
# domain, allowlist or certificate is detached first and deleted after.

resource "google_compute_global_address" "lb" {
  count = local.create_lb ? 1 : 0

  project = var.project_id
  name    = local.name_prefix
  labels  = local.labels

  depends_on = [google_project_service.main]
}

resource "google_compute_region_network_endpoint_group" "main" {
  for_each = local.lb_services

  project               = var.project_id
  name                  = "${local.name_prefix}-${each.key}"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  # Named from variables so the ordering rule above doesn't reach the Cloud Run service.
  cloud_run {
    service = "${local.name_prefix}-${each.key}"
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [google_project_service.main]
}

resource "google_compute_security_policy" "main" {
  for_each = { for name, service in local.lb_services : name => service.cidr_blocks if service.cidr_blocks != null }

  project = var.project_id
  name    = "${local.name_prefix}-${each.key}"

  # A rule takes at most 10 ranges.
  dynamic "rule" {
    for_each = chunklist(each.value, 10)
    content {
      action   = "allow"
      priority = 1000 + rule.key
      match {
        versioned_expr = "SRC_IPS_V1"
        config {
          src_ip_ranges = rule.value
        }
      }
    }
  }

  rule {
    action      = "deny(403)"
    priority    = 2147483647
    description = "Deny everything else"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [google_project_service.main]
}

resource "google_compute_backend_service" "main" {
  for_each = local.lb_services

  project               = var.project_id
  name                  = "${local.name_prefix}-${each.key}"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  security_policy       = try(google_compute_security_policy.main[each.key].id, null)

  backend {
    group = google_compute_region_network_endpoint_group.main[each.key].id
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_url_map" "main" {
  count = local.create_lb ? 1 : 0

  project         = var.project_id
  name            = local.name_prefix
  default_service = google_compute_backend_service.main[contains(keys(local.lb_services), "brms") ? "brms" : "agent"].id

  dynamic "host_rule" {
    for_each = local.lb_hosts
    content {
      hosts        = [host_rule.value.domain]
      path_matcher = host_rule.key
    }
  }

  dynamic "path_matcher" {
    for_each = local.lb_hosts
    content {
      name            = path_matcher.key
      default_service = path_matcher.value.backend_service_id
    }
  }
}

resource "google_certificate_manager_certificate" "main" {
  for_each = { for name, host in local.lb_hosts : name => host.domain if host.certificate_id == null }

  # The domain is part of the name so a changed domain gets a new certificate first.
  project = var.project_id
  name    = "${local.name_prefix}-${each.key}-${substr(sha1(each.value), 0, 8)}"
  labels  = local.labels

  managed {
    domains = [each.value]
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [google_project_service.main]
}

resource "google_certificate_manager_certificate_map" "main" {
  count = local.create_lb ? 1 : 0

  project = var.project_id
  name    = local.name_prefix
  labels  = local.labels

  depends_on = [google_project_service.main]
}

resource "google_certificate_manager_certificate_map_entry" "main" {
  for_each = local.lb_hosts

  project      = var.project_id
  name         = "${local.name_prefix}-${each.key}"
  map          = google_certificate_manager_certificate_map.main[0].name
  hostname     = each.value.domain
  certificates = [each.value.certificate_id != null ? each.value.certificate_id : google_certificate_manager_certificate.main[each.key].id]
  labels       = local.labels
}

resource "google_compute_target_https_proxy" "main" {
  count = local.create_lb ? 1 : 0

  project         = var.project_id
  name            = local.name_prefix
  url_map         = google_compute_url_map.main[0].id
  certificate_map = "//certificatemanager.googleapis.com/${google_certificate_manager_certificate_map.main[0].id}"

  depends_on = [google_certificate_manager_certificate_map_entry.main]
}

resource "google_compute_global_forwarding_rule" "https" {
  count = local.create_lb ? 1 : 0

  project               = var.project_id
  name                  = local.name_prefix
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb[0].id
  port_range            = "443"
  target                = google_compute_target_https_proxy.main[0].id
  labels                = local.labels
}

resource "google_compute_url_map" "redirect" {
  count = local.create_lb ? 1 : 0

  project = var.project_id
  name    = "${local.name_prefix}-redirect"

  default_url_redirect {
    https_redirect = true
    strip_query    = false
  }

  depends_on = [google_project_service.main]
}

resource "google_compute_target_http_proxy" "redirect" {
  count = local.create_lb ? 1 : 0

  project = var.project_id
  name    = "${local.name_prefix}-redirect"
  url_map = google_compute_url_map.redirect[0].id
}

resource "google_compute_global_forwarding_rule" "http" {
  count = local.create_lb ? 1 : 0

  project               = var.project_id
  name                  = "${local.name_prefix}-redirect"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb[0].id
  port_range            = "80"
  target                = google_compute_target_http_proxy.redirect[0].id
  labels                = local.labels
}
