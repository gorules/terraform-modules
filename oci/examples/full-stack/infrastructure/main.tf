terraform {
  required_version = ">= 1.14"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1"
    }
  }
}

provider "oci" {
  region              = var.region
  config_file_profile = var.oci_profile
}

# OCI accepts access policies in the home region of the tenancy only.
provider "oci" {
  alias               = "home"
  region              = coalesce(var.home_region, var.region)
  config_file_profile = var.oci_profile
}

module "gorules" {
  source = "../../.."

  providers = {
    oci      = oci
    oci.home = oci.home
  }

  compartment_id = var.compartment_id
  region         = var.region
  project_name   = var.project_name
  environment    = var.environment

  cluster = {
    api_allowed_cidr_blocks = var.api_allowed_cidr_blocks
  }

  storage = {
    access_group_id = var.storage_access_group_id
  }
}
