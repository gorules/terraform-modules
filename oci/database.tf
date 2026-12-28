resource "oci_psql_db_system" "main" {
  count = local.create_database ? 1 : 0

  compartment_id              = var.compartment_id
  display_name                = local.name_prefix
  db_version                  = var.database.version
  allow_major_version_upgrade = true # otherwise a new version deletes the database
  shape                       = var.database.shape
  instance_count              = var.database.instance_count
  instance_ocpu_count         = var.database.ocpus
  instance_memory_size_in_gbs = var.database.memory
  freeform_tags               = local.tags

  credentials {
    username = var.database.username

    password_details {
      password_type  = "VAULT_SECRET"
      secret_id      = oci_vault_secret.database_password[0].id
      secret_version = oci_vault_secret.database_password[0].current_version_number
    }
  }

  network_details {
    subnet_id = local.private_subnet_id
    nsg_ids   = [oci_core_network_security_group.main["database"].id]
  }

  storage_details {
    is_regionally_durable = length(local.availability_domains) > 1
    availability_domain   = length(local.availability_domains) > 1 ? null : local.availability_domains[0]
    system_type           = "OCI_OPTIMIZED_STORAGE"
  }

  management_policy {
    backup_policy {
      kind           = "DAILY"
      retention_days = var.database.backup_retention_period
      backup_start   = "02:00"
    }

    pitr_policy {
      kind         = "STANDARD"
      restore_days = var.database.backup_retention_period
    }
  }
}

data "oci_psql_db_system_connection_detail" "main" {
  count = local.create_database ? 1 : 0

  db_system_id = oci_psql_db_system.main[0].id
}
