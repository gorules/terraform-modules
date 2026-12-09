locals {
  secrets = {
    for name, id in var.secrets : name => {
      project = split("/", id)[1]
      secret  = split("/", id)[3]
      version = lookup(var.secret_versions, name, try(split("/", id)[5], "latest"))
    }
  }

  health_path = "/api/health"
}

resource "google_secret_manager_secret_iam_member" "main" {
  for_each = local.secrets

  project   = each.value.project
  secret_id = each.value.secret
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.service_account_email}"
}

resource "google_cloud_run_v2_service" "main" {
  project  = var.project_id
  name     = var.name
  location = var.region
  labels   = var.labels

  ingress = var.ingress
  # Behind a load balancer the run.app address would bypass it.
  default_uri_disabled = var.ingress == "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  invoker_iam_disabled = true
  deletion_protection  = false

  scaling {
    min_instance_count = var.min_instances
    max_instance_count = var.max_instances
  }

  template {
    service_account                  = var.service_account_email
    max_instance_request_concurrency = 80

    scaling {
      cpu_utilization = var.cpu_target / 100
    }

    # Only private ranges go through the VPC, so internet egress needs no NAT.
    dynamic "vpc_access" {
      for_each = var.subnetwork == null ? [] : [var.subnetwork]
      content {
        egress = "PRIVATE_RANGES_ONLY"
        network_interfaces {
          subnetwork = vpc_access.value
        }
      }
    }

    containers {
      image = var.image

      ports {
        container_port = var.port
      }

      resources {
        limits = {
          cpu    = tostring(var.cpu)
          memory = var.memory
        }
        # The apps work between requests, so CPU stays allocated.
        cpu_idle = false
      }

      dynamic "env" {
        for_each = var.env
        content {
          name  = env.value.name
          value = env.value.value
        }
      }

      dynamic "env" {
        for_each = local.secrets
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = "projects/${env.value.project}/secrets/${env.value.secret}"
              version = env.value.version
            }
          }
        }
      }

      startup_probe {
        period_seconds    = 10
        timeout_seconds   = 5
        failure_threshold = 12
        http_get {
          path = local.health_path
          port = var.port
        }
      }

      liveness_probe {
        period_seconds    = 10
        timeout_seconds   = 5
        failure_threshold = 3
        http_get {
          path = local.health_path
          port = var.port
        }
      }

      readiness_probe {
        period_seconds    = 10
        timeout_seconds   = 5
        failure_threshold = 3
        http_get {
          path = local.health_path
          port = var.port
        }
      }
    }
  }

  # Cloud Run checks access to the secrets when it creates a revision.
  depends_on = [google_secret_manager_secret_iam_member.main]
}
