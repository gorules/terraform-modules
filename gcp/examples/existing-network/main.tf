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
  source = "../.."

  project_id   = var.project_id
  region       = var.region
  project_name = var.project_name
  environment  = var.environment

  network = {
    network_id    = var.network_id
    subnetwork_id = var.subnetwork_id
  }

  brms = {
    license_key_secret_id = var.license_key_secret_id
    max_instances         = 4
  }

  agent = {
    min_instances = 2
    max_instances = 20
  }
}
