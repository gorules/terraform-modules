locals {
  database_iam = local.create_brms && var.database.auth == "iam"

  # The name Cloud SQL registers for the endpoint in the network's DNS.
  database_host = local.create_brms ? trimsuffix(one([
    for dns in google_sql_database_instance.main[0].dns_names : dns.name
    if dns.connection_type == "PRIVATE_SERVICE_CONNECT" && dns.dns_scope == "INSTANCE" && endswith(trimsuffix(dns.name, "."), ".sql-psc.goog")
  ]), ".") : null
}

resource "google_sql_database_instance" "main" {
  count = local.create_brms ? 1 : 0

  project             = var.project_id
  name                = "${local.name_prefix}-${random_id.suffix.hex}"
  region              = var.region
  database_version    = "POSTGRES_${var.database.version}"
  deletion_protection = var.database.deletion_protection

  settings {
    edition                     = startswith(var.database.tier, "db-perf-optimized") ? "ENTERPRISE_PLUS" : "ENTERPRISE"
    tier                        = var.database.tier
    availability_type           = var.database.high_availability ? "REGIONAL" : "ZONAL"
    disk_size                   = var.database.disk_size_gb
    deletion_protection_enabled = var.database.deletion_protection
    user_labels                 = local.labels

    dynamic "database_flags" {
      for_each = local.database_iam ? ["on"] : []
      content {
        name  = "cloudsql.iam_authentication"
        value = database_flags.value
      }
    }

    backup_configuration {
      enabled                        = true
      point_in_time_recovery_enabled = true

      backup_retention_settings {
        retained_backups = var.database.retained_backups
      }
    }

    ip_configuration {
      ipv4_enabled = false
      ssl_mode     = "ENCRYPTED_ONLY"

      psc_config {
        psc_enabled               = true
        psc_auto_dns_enabled      = true
        allowed_consumer_projects = [var.project_id]

        psc_auto_connections {
          consumer_network = google_compute_network.main[0].id
        }
      }
    }
  }

  # The disk grows on its own. Without this the next apply would replace the instance to shrink it.
  lifecycle {
    ignore_changes = [settings[0].disk_size]
  }

  depends_on = [
    google_project_service.main,
    google_network_connectivity_service_connection_policy.sql,
  ]
}

resource "google_sql_database" "main" {
  count = local.create_brms ? 1 : 0

  project         = var.project_id
  instance        = google_sql_database_instance.main[0].name
  name            = "gorules"
  deletion_policy = "ABANDON"
}

ephemeral "random_password" "database" {
  count = local.create_brms && !local.database_iam ? 1 : 0

  length  = 32
  special = false
}

# The API can't delete a user that owns objects, so the user goes with the instance.
resource "google_sql_user" "brms" {
  count = local.create_brms ? 1 : 0

  project         = var.project_id
  instance        = google_sql_database_instance.main[0].name
  deletion_policy = "ABANDON"

  # With IAM the user is the BRMS service account. It gets the role a password user has by default.
  name                = local.database_iam ? trimsuffix(google_service_account.brms[0].email, ".gserviceaccount.com") : "gorules"
  type                = local.database_iam ? "CLOUD_IAM_SERVICE_ACCOUNT" : null
  database_roles      = local.database_iam ? ["cloudsqlsuperuser"] : null
  password_wo         = local.database_iam ? null : ephemeral.random_password.database[0].result
  password_wo_version = local.database_iam ? null : var.database.password_version
}

resource "google_project_iam_member" "brms_database" {
  count = local.database_iam ? 1 : 0

  project = var.project_id
  role    = "roles/cloudsql.instanceUser"
  member  = google_service_account.brms[0].member
}

resource "google_secret_manager_secret" "database_password" {
  count = local.create_brms && !local.database_iam ? 1 : 0

  project   = var.project_id
  secret_id = "${local.name_prefix}-database-password"
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.main]
}

resource "google_secret_manager_secret_version" "database_password" {
  count = local.create_brms && !local.database_iam ? 1 : 0

  secret                 = google_secret_manager_secret.database_password[0].id
  secret_data_wo         = ephemeral.random_password.database[0].result
  secret_data_wo_version = tostring(var.database.password_version)

  # Keeps the stored password in step with the one set on the user.
  lifecycle {
    replace_triggered_by = [google_sql_user.brms[0]]
  }
}
