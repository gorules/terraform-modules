locals {
  use_vault    = local.create_database
  create_vault = local.use_vault && var.vault.key_id == null

  vault_id        = local.create_vault ? oci_kms_vault.main[0].id : var.vault.vault_id
  key_id          = local.create_vault ? oci_kms_key.main[0].id : var.vault.key_id
  crypto_endpoint = local.create_vault ? oci_kms_vault.main[0].crypto_endpoint : one(data.oci_kms_vault.existing[*].crypto_endpoint)

  # The apps step runs BRMS in this namespace under this service account. The policies name both.
  kubernetes_namespace = "gorules"
  brms_service_account = "gorules-brms"
}

data "oci_kms_vault" "existing" {
  count = local.use_vault && !local.create_vault ? 1 : 0

  vault_id = var.vault.vault_id

  lifecycle {
    postcondition {
      condition     = self.compartment_id == var.compartment_id
      error_message = "The existing vault must be in compartment_id."
    }
  }
}

resource "oci_kms_vault" "main" {
  count = local.create_vault ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = local.name_prefix
  vault_type     = "DEFAULT"
  freeform_tags  = local.tags
}

# Encrypts the database password and, with the oci-vault secrets provider, the BRMS secrets.
resource "oci_kms_key" "main" {
  count = local.create_vault ? 1 : 0

  compartment_id      = var.compartment_id
  display_name        = local.name_prefix
  management_endpoint = oci_kms_vault.main[0].management_endpoint
  protection_mode     = var.vault.protection_mode
  freeform_tags       = local.tags

  key_shape {
    algorithm = "AES"
    length    = 32
  }
}

# Vault generates the password. It never reaches the Terraform state.
resource "oci_vault_secret" "database_password" {
  count = local.create_database ? 1 : 0

  compartment_id         = var.compartment_id
  vault_id               = local.vault_id
  key_id                 = local.key_id
  secret_name            = "${local.name_prefix}-database-password-${random_id.suffix.hex}"
  enable_auto_generation = true
  freeform_tags          = local.tags

  secret_generation_context {
    generation_type     = "PASSPHRASE"
    generation_template = "DBAAS_DEFAULT_PASSWORD"
    passphrase_length   = 30
  }
}

resource "oci_identity_policy" "brms" {
  count    = local.create_database ? 1 : 0
  provider = oci.home

  compartment_id = var.compartment_id
  name           = "${local.name_prefix}-brms-${random_id.suffix.hex}"
  description    = "BRMS pods read the database password and use the encryption key"
  freeform_tags  = local.tags

  statements = concat(
    ["Allow any-user to read secret-bundles in compartment id ${var.compartment_id} where all {${local.brms_principal}, target.secret.id='${oci_vault_secret.database_password[0].id}'}"],
    var.brms_secrets_provider == "oci-vault" ? ["Allow any-user to {KEY_ENCRYPT, KEY_DECRYPT} in compartment id ${var.compartment_id} where all {${local.brms_principal}, target.key.id='${local.key_id}'}"] : []
  )
}

locals {
  brms_principal = join(", ", [
    "request.principal.type='workload'",
    "request.principal.namespace='${local.kubernetes_namespace}'",
    "request.principal.service_account='${local.brms_service_account}'",
    "request.principal.cluster_id='${oci_containerengine_cluster.main.id}'",
  ])
}
