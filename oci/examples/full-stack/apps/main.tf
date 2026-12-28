terraform {
  required_version = ">= 1.14"

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.1.1"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 3.2.1"
    }
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1"
    }
  }
}

# Use the backend of the infrastructure step here.
data "terraform_remote_state" "infrastructure" {
  backend = "local"

  config = {
    path = "../infrastructure/terraform.tfstate"
  }
}

locals {
  cluster = data.terraform_remote_state.infrastructure.outputs.cluster

  # The OCI CLI signs in to the cluster.
  exec = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "oci"
    args = [
      "ce", "cluster", "generate-token",
      "--cluster-id", local.cluster.id,
      "--region", local.cluster.region,
      "--profile", var.oci_profile,
    ]
  }
}

provider "oci" {
  region              = local.cluster.region
  config_file_profile = var.oci_profile
}

provider "kubernetes" {
  host                   = local.cluster.host
  cluster_ca_certificate = local.cluster.ca_certificate

  exec {
    api_version = local.exec.api_version
    command     = local.exec.command
    args        = local.exec.args
  }
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster.host
    cluster_ca_certificate = local.cluster.ca_certificate
    exec                   = local.exec
  }
}

module "gorules" {
  source = "../../../modules/apps"

  platform = data.terraform_remote_state.infrastructure.outputs.platform

  brms = {
    image               = "docker.io/gorules/brms:2.3.2-nonroot"
    min_count           = 2
    max_count           = 4
    domain              = var.brms_domain
    certificate         = file(var.brms_certificate_file)
    allowed_cidr_blocks = var.brms_allowed_cidr_blocks
  }

  agent = {
    image               = "docker.io/gorules/agent:2.0.4"
    min_count           = 2
    max_count           = 10
    allowed_cidr_blocks = var.agent_allowed_cidr_blocks
  }

  secrets          = merge(var.secrets, { brms_private_key = file(var.brms_private_key_file) })
  secrets_revision = var.secrets_revision
}
