locals {
  create_bucket = (local.create_agent || local.create_brms) && var.storage.bucket_name == null
  bucket_name   = local.create_bucket ? google_storage_bucket.main[0].name : var.storage.bucket_name
}

resource "google_storage_bucket" "main" {
  count = local.create_bucket ? 1 : 0

  project  = var.project_id
  name     = "${local.name_prefix}-rules-${random_id.suffix.hex}"
  location = var.region
  labels   = local.labels

  force_destroy = var.storage.force_destroy

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = var.storage.versioning
  }

  depends_on = [google_project_service.main]
}

resource "google_storage_bucket_iam_member" "agent" {
  count = local.create_agent ? 1 : 0

  bucket = local.bucket_name
  role   = "roles/storage.objectViewer"
  member = google_service_account.agent[0].member
}

# BRMS writes objects and reads the bucket metadata, which no object role grants.
resource "google_storage_bucket_iam_member" "brms" {
  for_each = local.create_brms ? toset(["roles/storage.objectUser", "roles/storage.legacyBucketReader"]) : []

  bucket = local.bucket_name
  role   = each.value
  member = google_service_account.brms[0].member
}
