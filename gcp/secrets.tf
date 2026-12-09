locals {
  generated_secrets = local.create_brms ? toset(concat(["cookie-secret"], local.use_kms ? [] : ["secrets-master-key"])) : []

  create_kms_key = local.use_kms && try(var.brms.kms_key_id, null) == null
  kms_key_id     = local.create_kms_key ? google_kms_crypto_key.brms[0].id : try(var.brms.kms_key_id, null)
}

ephemeral "random_password" "generated" {
  for_each = local.generated_secrets

  length  = 64
  special = false
}

resource "google_secret_manager_secret" "generated" {
  for_each = local.generated_secrets

  project   = var.project_id
  secret_id = "${local.name_prefix}-brms-${each.value}"
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.main]
}

# Written once. Later applies keep the stored value.
resource "google_secret_manager_secret_version" "generated" {
  for_each = local.generated_secrets

  secret                 = google_secret_manager_secret.generated[each.value].id
  secret_data_wo         = ephemeral.random_password.generated[each.value].result
  secret_data_wo_version = "1"
}

# Key rings can't be deleted and key names can't be reused. The suffix keeps the names unique.
resource "google_kms_key_ring" "brms" {
  count = local.create_kms_key ? 1 : 0

  project  = var.project_id
  name     = "${local.name_prefix}-${random_id.suffix.hex}"
  location = var.region

  depends_on = [google_project_service.main]
}

resource "google_kms_crypto_key" "brms" {
  count = local.create_kms_key ? 1 : 0

  name     = "brms-secrets"
  key_ring = google_kms_key_ring.brms[0].id
  labels   = local.labels
}

resource "google_kms_crypto_key_iam_member" "brms" {
  count = local.use_kms ? 1 : 0

  crypto_key_id = local.kms_key_id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = google_service_account.brms[0].member
}
