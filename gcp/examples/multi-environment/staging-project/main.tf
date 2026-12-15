terraform {
  required_version = ">= 1.14"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 8.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

module "gorules" {
  source = "../../.."

  project_id   = var.project_id
  region       = var.region
  project_name = var.project_name
  environment  = "staging"

  agent = {
    min_instances = 2
    max_instances = 20
  }
}

# Lets BRMS in the management project publish to this bucket.
resource "google_storage_bucket_iam_member" "brms" {
  for_each = toset(["roles/storage.objectUser", "roles/storage.legacyBucketReader"])

  bucket = module.gorules.bucket_name
  role   = each.value
  member = "serviceAccount:${var.brms_service_account_email}"
}
