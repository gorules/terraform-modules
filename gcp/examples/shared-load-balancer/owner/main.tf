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
  environment  = var.environment

  agent = {
    min_instances = 2
    max_instances = 20
    domain        = var.domain
  }

  attached_agents = var.attached_agents
}
